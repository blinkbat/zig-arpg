const std = @import("std");
const world = @import("world.zig");
const Character = @import("progression.zig").Character;

const file_name = "character.json";
const version = 1;
const byte_limit = 4096;
const save_delay: f32 = 0.6;

const Document = struct {
    version: u16,
    character: Character,
};

fn write(document: Document, out: anytype) !void {
    try std.json.stringify(document, .{ .whitespace = .indent_2 }, out);
    try out.writeByte('\n');
}

fn saveTo(dir: std.fs.Dir, character: Character) !void {
    try world.writeAtomic(dir, file_name, Document{ .version = version, .character = character }, write, byte_limit);
}

fn loadFrom(dir: std.fs.Dir) !Character {
    const bytes = try dir.readFileAlloc(std.heap.page_allocator, file_name, byte_limit);
    defer std.heap.page_allocator.free(bytes);
    const parsed = try std.json.parseFromSlice(Document, std.heap.page_allocator, bytes, .{});
    defer parsed.deinit();
    if (parsed.value.version != version) return error.UnsupportedCharacterVersion;
    if (!parsed.value.character.tree.valid()) return error.InvalidPassiveTree;
    return parsed.value.character;
}

fn load() !Character {
    var dir = try world.storeDir(null, "", false);
    defer dir.close();
    return loadFrom(dir);
}

fn save(character: Character) !void {
    var dir = try world.storeDir(null, "", true);
    defer dir.close();
    try saveTo(dir, character);
}

pub const Store = struct {
    saved: Character = .{},
    observed: Character = .{},
    delay: f32 = 0,
    protected: bool = false,

    pub fn open() Store {
        const saved = load() catch |err| switch (err) {
            error.FileNotFound => return .{},
            else => {
                std.log.warn("Cannot read the character save ({s})", .{@errorName(err)});
                return .{ .protected = true };
            },
        };
        return .{ .saved = saved, .observed = saved };
    }

    pub fn update(s: *Store, current: Character, dt: f32) void {
        if (s.protected or std.meta.eql(s.saved, current)) return;
        if (!std.meta.eql(current, s.observed)) {
            s.observed = current;
            s.delay = save_delay;
        }
        s.delay -= dt;
        if (s.delay <= 0) s.flush(current);
    }

    pub fn flush(s: *Store, current: Character) void {
        if (s.protected or std.meta.eql(s.saved, current)) return;
        save(current) catch |err| {
            std.log.warn("Cannot save character progress ({s})", .{@errorName(err)});
            s.delay = 3;
            return;
        };
        s.saved = current;
    }
};

test "character progress restores hand slots, passive IDs and a memorized spell" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var character = Character{ .souls = 41, .memorized = .firebolt };
    character.loadout.put(.left, 1, .staff);
    character.loadout.cycle(.left);
    try std.testing.expect(character.tree.buy(&character.souls, 10));
    try std.testing.expect(character.tree.buy(&character.souls, 10));
    try std.testing.expect(character.tree.allocate(.intelligence));
    try saveTo(tmp.dir, character);
    try std.testing.expectEqualDeep(character, try loadFrom(tmp.dir));
    character.tree.owned |= @as(u32, 1) << 31;
    try saveTo(tmp.dir, character);
    try std.testing.expectError(error.InvalidPassiveTree, loadFrom(tmp.dir));
}
