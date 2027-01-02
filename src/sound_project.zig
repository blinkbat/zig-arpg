const std = @import("std");
const mix = @import("sound_mix.zig");
const store = @import("world_store.zig");
const bank_mod = @import("sound_bank.zig");
const Bank = bank_mod.Bank;
const Key = bank_mod.Key;
const themes = @import("sound_theme.zig");
const Theme = themes.Theme;
const a = mix.alloc;
const Name = mix.Name;
const magic = "WTRACK1\n";
const extension = ".take";
const max_size = 256 * 1024 * 1024;
const max_header = 512 * 1024;
const max_wave = 128 * 1024 * 1024;
pub const trim_floor_db = -45;
const Info = struct {
    name: Name,
    lanes: [mix.tracks]mix.Track,
    blocks: []const mix.Block,
    normalize: bool,
    gain: f32,
    lengths: []const u32,
    home: Key = .{},
    theme: ?Theme = null,
};
// A sound made for one action has that action as its home. Library sounds have none.
pub const Item = struct {
    id: u64,
    name: Name,
    home: Key = .{},
    theme: ?Theme = null,

    pub fn shelved(item: *const Item) bool {
        return item.home.items().len == 0;
    }
    pub fn belongs(item: *const Item, key: []const u8) bool {
        return item.id != 0 and !item.shelved() and bank_mod.sameEvent(item.home.items(), key);
    }
};
pub const Library = struct {
    list: std.ArrayListUnmanaged(Item) = .{},
    revision: u64 = 0,
    pub fn deinit(lib: *Library) void {
        lib.list.deinit(a);
        lib.* = .{};
    }
    fn less(_: void, x: Item, y: Item) bool {
        const first = themes.rank(x.theme);
        const second = themes.rank(y.theme);
        return if (first == second) std.ascii.lessThanIgnoreCase(x.name.items(), y.name.items()) else first < second;
    }
    pub fn arrange(lib: *Library) void {
        std.mem.sort(Item, lib.list.items, {}, less);
        lib.revision +%= 1;
    }
    pub fn put(lib: *Library, item: Item) !void {
        lib.drop(item.id);
        try lib.list.append(a, item);
        lib.arrange();
    }
    pub fn drop(lib: *Library, id: u64) void {
        for (lib.list.items, 0..) |*item, i| if (item.id == id) {
            _ = lib.list.orderedRemove(i);
            lib.revision +%= 1;
            return;
        };
    }
    pub fn scan(lib: *Library, root: ?std.fs.Dir) !void {
        lib.list.clearRetainingCapacity();
        lib.revision +%= 1;
        var dir = try directory(root);
        defer dir.close();
        var scratch = std.heap.ArenaAllocator.init(a);
        defer scratch.deinit();
        var iter = dir.iterate();
        var bad = false;
        while (try iter.next()) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, extension)) continue;
            const id = std.fmt.parseInt(u64, entry.name[0 .. entry.name.len - extension.len], 16) catch continue;
            if (id == 0) continue;
            var buf: Filename = undefined;
            if (!std.mem.eql(u8, entry.name, path(&buf, id))) continue;
            var file = dir.openFile(entry.name, .{}) catch {
                bad = true;
                continue;
            };
            defer file.close();
            var buffered = std.io.bufferedReaderSize(1024, file.reader());
            defer _ = scratch.reset(.retain_capacity);
            const info = readHeader(buffered.reader(), scratch.allocator()) catch {
                bad = true;
                continue;
            };
            try lib.list.append(a, .{ .id = id, .name = info.name, .home = info.home, .theme = info.theme });
        }
        lib.arrange();
        if (bad) return error.SomeSoundsUnreadable;
    }
    pub fn named(lib: *const Library, name: []const u8) ?u64 {
        for (lib.list.items) |*item| if (item.shelved() and std.ascii.eqlIgnoreCase(item.name.items(), name)) return item.id;
        return null;
    }
    pub fn find(lib: *const Library, id: u64) ?*const Item {
        for (lib.list.items) |*item| if (item.id == id) return item;
        return null;
    }
    pub fn import(lib: *Library, root: ?std.fs.Dir, file: []const u8, theme: ?Theme) !void {
        const name = try titleOf(file);
        if (lib.named(name.items()) != null) return error.DuplicateName;
        var project = Project{};
        defer project.deinit();
        try project.addOwned(try readWave(file), 0, 0);
        try project.trim(0);
        project.state.blocks.slice()[0].at = 0;
        project.state.normalize = true;
        project.state.name = name;
        project.theme = theme;
        try lib.list.ensureUnusedCapacity(a, 1);
        try project.save(root, false);
        lib.list.appendAssumeCapacity(project.item());
        lib.revision +%= 1;
    }
};
pub fn titleOf(file: []const u8) !Name {
    const title = @import("map_names.zig").titleName(std.fs.path.stem(file));
    return Name.fromSlice(title.constSlice());
}
pub fn readWave(file: []const u8) ![]f32 {
    const bytes = try std.fs.cwd().readFileAlloc(a, file, max_wave);
    defer a.free(bytes);
    return @import("sound_io.zig").decode(bytes);
}
fn directory(root: ?std.fs.Dir) !std.fs.Dir {
    var base = try store.storeRoot(root, true);
    defer base.close();
    try base.makePath("sounds");
    return base.openDir("sounds", .{ .iterate = true });
}
const filename_format = "{x}" ++ extension;
const Filename = [std.fmt.count(filename_format, .{std.math.maxInt(u64)})]u8;
fn path(buf: *Filename, id: u64) []const u8 {
    return std.fmt.bufPrint(buf, filename_format, .{id}) catch unreachable;
}
fn readHeader(reader: anytype, scratch: std.mem.Allocator) !Info {
    var sig: [magic.len]u8 = undefined;
    try reader.readNoEof(&sig);
    if (!std.mem.eql(u8, &sig, magic)) return error.InvalidProject;
    const n = try reader.readInt(u32, .little);
    if (n > max_header) return error.InvalidProject;
    const bytes = try scratch.alloc(u8, n);
    try reader.readNoEof(bytes);
    const info = try std.json.parseFromSliceLeaky(Info, scratch, bytes, .{});
    if (!@import("map_names.zig").validTitle(info.name.items()) or info.blocks.len > mix.capacity or info.lengths.len > mix.capacity or !mix.validGain(info.gain)) return error.InvalidProject;
    for (info.lanes) |lane| if (!mix.validGain(lane.gain)) return error.InvalidProject;
    for (info.lengths) |len| if (len == 0 or len > mix.limit) return error.InvalidProject;
    for (info.blocks) |b| {
        if (b.source >= info.lengths.len or !b.validSource(info.lengths[b.source]) or !b.fitsTimeline()) return error.InvalidProject;
    }
    return info;
}
pub fn forget(root: ?std.fs.Dir, id: u64) !void {
    var dir = try directory(root);
    defer dir.close();
    var buf: Filename = undefined;
    try dir.deleteFile(path(&buf, id));
}
pub fn remove(bank: *Bank, id: u64) !void {
    if (bank.blocked) return error.UnreadableBank;
    var dir = try directory(bank.root);
    defer dir.close();
    var buf: Filename = undefined;
    const file = path(&buf, id);
    const entry = bank.find(id) orelse return dir.deleteFile(file);
    var old = try store.stageRemoval(dir, file);
    defer old.deinit();
    bank.change(id, entry.name, &.{}, null) catch |err| {
        try store.restoreRemoval(&old, file);
        return err;
    };
}
pub const Project = struct {
    pub const history_limit = 64;

    id: u64 = 0,
    revision: u64 = 0,
    home: Key = .{},
    theme: ?Theme = null,
    state: mix.State = .{},
    saved: mix.State = .{},
    sources: std.ArrayListUnmanaged(mix.Samples) = .{},
    undo: std.ArrayListUnmanaged(mix.State) = .{},
    redo: std.ArrayListUnmanaged(mix.State) = .{},

    pub fn deinit(p: *Project) void {
        for (p.sources.items) |data| a.free(data);
        p.sources.deinit(a);
        p.undo.deinit(a);
        p.redo.deinit(a);
        p.* = .{};
    }
    pub fn dirty(p: *const Project) bool {
        return !p.state.same(&p.saved);
    }
    pub fn belongs(p: *const Project, key: []const u8) bool {
        return p.item().belongs(key);
    }
    pub fn change(p: *Project, before: *const mix.State) void {
        if (before.same(&p.state)) return;
        p.revision +%= 1;
        if (p.undo.items.len == history_limit) _ = p.undo.orderedRemove(0);
        p.undo.append(a, before.*) catch {};
        p.redo.clearRetainingCapacity();
    }
    pub fn step(p: *Project, back: bool) !void {
        const from = if (back) &p.undo else &p.redo;
        const to = if (back) &p.redo else &p.undo;
        if (from.items.len == 0) return;
        try to.append(a, p.state);
        p.state = from.pop().?;
        p.revision +%= 1;
    }
    pub fn available(p: *const Project) usize {
        var space: usize = (max_size - max_header) / @sizeOf(f32);
        for (p.sources.items) |take| space -|= take.len;
        return if (p.sources.items.len >= std.math.maxInt(@FieldType(mix.Block, "source"))) 0 else space;
    }
    pub fn addOwned(p: *Project, data: []f32, at: u32, track: u8) !void {
        errdefer a.free(data);
        if (data.len > mix.limit) return error.TakeTooLong;
        try p.addBlock(data, .{ .source = 0, .track = track, .at = at, .len = @intCast(data.len) });
    }
    pub fn addBlock(p: *Project, new_source: ?mix.Samples, block: mix.Block) !void {
        if (!block.fitsTimeline()) return error.TakeTooLong;
        const data = new_source orelse if (block.source < p.sources.items.len) p.sources.items[block.source] else return error.InvalidProject;
        if (!block.validSource(data.len)) return error.InvalidProject;
        if (p.state.blocks.len >= mix.capacity) return error.TooManyBlocks;
        var next = block;
        if (new_source != null) {
            if (data.len > p.available()) return error.SaveAndReopen;
            try p.sources.append(a, data);
            next.source = @intCast(p.sources.items.len - 1);
        }
        p.state.blocks.appendAssumeCapacity(next);
    }
    pub fn trim(p: *Project, index: usize) !void {
        const block = &p.state.blocks.slice()[index];
        const data = p.sources.items[block.source];
        const floor = mix.amp(trim_floor_db);
        var first: u32 = 0;
        var end = block.len;
        while (first < end and @abs(block.sample(data, first)) < floor) first += 1;
        if (first == end) return error.EmptyMix;
        while (end > first and @abs(block.sample(data, end - 1)) < floor) end -= 1;
        const margin = 10 * mix.frames_per_ms;
        const hidden = block.trims(data.len);
        block.setTrim(data.len, hidden[0] + (first -| margin), hidden[1] + (block.len -| (end + margin)));
    }
    // The old recording stays for undo.
    pub fn bake(p: *Project, index: usize) !void {
        return p.bakeWithGain(index, 0);
    }
    pub fn bakeWithGain(p: *Project, index: usize, added_db: f32) !void {
        const block = &p.state.blocks.slice()[index];
        const data = try mix.bake(block.*, p.sources.items[block.source]);
        errdefer a.free(data);
        const peak = @import("sound_effects.zig").peakOf(data);
        if (peak == 0) return error.EmptyMix;
        if (data.len > p.available()) return error.SaveAndReopen;
        const level = mix.amp(added_db);
        const scale = @max(1, peak * level);
        const gain = mix.db(scale);
        if (gain > mix.Style.gain_knob.high) return error.TooLoud;
        for (data) |*v| v.* = std.math.clamp(v.* * level / scale, -1, 1);
        try p.sources.append(a, data);
        block.* = .{ .source = @intCast(p.sources.items.len - 1), .track = block.track, .at = block.at, .len = @intCast(data.len), .style = @import("sound_style.zig").plain };
        block.style.gain = gain;
    }
    pub fn renderForPublication(p: *const Project) ![]f32 {
        const data = try mix.render(&p.state, p.sources.items, null);
        errdefer a.free(data);
        if (mix.silentPcm(data)) return error.EmptyMix;
        return data;
    }
    pub fn save(p: *Project, root: ?std.fs.Dir, as_copy: bool) !void {
        if (!@import("map_names.zig").validTitle(p.state.name.items())) return error.NameRequired;
        var dir = try directory(root);
        defer dir.close();
        var buf: Filename = undefined;
        const create = p.id == 0 or as_copy;
        const id = if (create) std.crypto.random.int(u64) | 1 else p.id;
        try store.publishFile(dir, path(&buf, id), p, write, max_size, if (create) .create else .replace);
        p.id = id;
        p.saved = p.state;
    }
    pub fn item(p: *const Project) Item {
        return .{ .id = p.id, .name = p.state.name, .home = p.home, .theme = p.theme };
    }
    pub fn shelve(p: *Project, root: ?std.fs.Dir, name: Name) !Item {
        const id = p.id;
        const home = p.home;
        const own_name = p.state.name;
        const saved = p.saved;
        defer {
            p.id = id;
            p.home = home;
            p.state.name = own_name;
            p.saved = saved;
        }
        p.home = .{};
        p.state.name = name;
        try p.save(root, true);
        return p.item();
    }
    fn write(p: *const Project, w: anytype) !void {
        var lengths = std.BoundedArray(u32, mix.capacity){};
        var indices = std.BoundedArray(u16, mix.capacity){};
        var blocks = p.state.blocks;
        for (blocks.slice()) |*b| {
            const source = b.source;
            const index = std.mem.indexOfScalar(u16, indices.constSlice(), source) orelse blk: {
                indices.appendAssumeCapacity(source);
                lengths.appendAssumeCapacity(@intCast(p.sources.items[source].len));
                break :blk indices.len - 1;
            };
            b.source = @intCast(index);
        }
        const info = Info{ .name = p.state.name, .lanes = p.state.lanes, .blocks = blocks.constSlice(), .normalize = p.state.normalize, .gain = p.state.gain, .lengths = lengths.constSlice(), .home = p.home, .theme = p.theme };
        const json = try std.json.stringifyAlloc(a, info, .{});
        defer a.free(json);
        if (json.len > max_header) return error.InvalidProject;
        try w.writeAll(magic);
        try w.writeInt(u32, @intCast(json.len), .little);
        try w.writeAll(json);
        for (indices.constSlice()) |i| try w.writeAll(std.mem.sliceAsBytes(p.sources.items[i]));
    }
    pub fn load(root: ?std.fs.Dir, id: u64) !Project {
        var dir = try directory(root);
        defer dir.close();
        var buf: Filename = undefined;
        var file = try dir.openFile(path(&buf, id), .{});
        defer file.close();
        var scratch = std.heap.ArenaAllocator.init(a);
        defer scratch.deinit();
        const info = try readHeader(file.reader(), scratch.allocator());
        var size = try file.getPos();
        for (info.lengths) |n| size += n * @sizeOf(f32);
        if (size > max_size or size != try file.getEndPos()) return error.InvalidProject;
        var p = Project{ .id = id, .home = info.home, .theme = info.theme };
        errdefer p.deinit();
        p.state = .{ .name = info.name, .gain = info.gain, .normalize = info.normalize, .lanes = info.lanes, .blocks = try .fromSlice(info.blocks) };
        p.saved = p.state;
        for (info.lengths) |len| {
            const data = try a.alloc(f32, len);
            errdefer a.free(data);
            try file.reader().readNoEof(std.mem.sliceAsBytes(data));
            for (data) |v| if (!(@abs(v) <= 1)) return error.InvalidProject;
            try p.sources.append(a, data);
        }
        return p;
    }
};
pub fn wave(data: mix.Samples, w: anytype) !void {
    const bytes: u32 = @intCast(data.len * @sizeOf(mix.Pcm));
    try w.writeAll("RIFF");
    try w.writeInt(u32, 36 + bytes, .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, 16, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u32, mix.rate, .little);
    try w.writeInt(u32, mix.rate * @sizeOf(mix.Pcm), .little);
    try w.writeInt(u16, @sizeOf(mix.Pcm), .little);
    try w.writeInt(u16, @bitSizeOf(mix.Pcm), .little);
    try w.writeAll("data");
    try w.writeInt(u32, bytes, .little);
    try mix.writePcm(data, w);
}
pub fn exportWave(root: ?std.fs.Dir, data: mix.Samples, buf: []u8) ![]const u8 {
    var dir = try directory(root);
    defer dir.close();
    const name = try std.fmt.bufPrint(buf, "mix-{d}.wav", .{std.time.milliTimestamp()});
    try store.publishFile(dir, name, data, wave, max_size, .create);
    return name;
}

test "project lifecycle saves split takes once with non destructive filters and independent history" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var p = Project{};
    defer p.deinit();
    try p.addOwned(try a.dupe(f32, &.{ 0.5, 0.1, -0.2 }), 3, 2);
    p.state.name = try Name.fromSlice("test_voice");
    const before = p.state;
    try p.state.split(0, 4);
    p.state.blocks.slice()[1].style.room = 24;
    p.change(&before);
    try p.step(true);
    try std.testing.expect(p.state.same(&before));
    try p.step(false);
    try p.save(temp.dir, false);
    var result = try Project.load(temp.dir, p.id);
    defer result.deinit();
    try std.testing.expect(result.state.same(&p.state) and result.sources.items.len == 1);
    var bank = Bank{ .root = temp.dir, .blocked = true };
    try std.testing.expectError(error.UnreadableBank, remove(&bank, p.id));
    bank.blocked = false;
    try remove(&bank, p.id);
    try std.testing.expectError(error.FileNotFound, Project.load(temp.dir, p.id));
}

test "the library ignores noncanonical session filenames" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var p = Project{ .id = 1 };
    defer p.deinit();
    p.state.name = try Name.fromSlice("test_original");
    try p.save(temp.dir, false);
    try temp.dir.copyFile("sounds/1.take", temp.dir, "sounds/01.take", .{});
    var lib = Library{};
    defer lib.deinit();
    try lib.scan(temp.dir);
    try std.testing.expectEqual(1, lib.list.items.len);
    var bank = Bank{ .root = temp.dir };
    try remove(&bank, 1);
    try lib.scan(temp.dir);
    try std.testing.expectEqual(0, lib.list.items.len);
}

test "a partial scan keeps independent sound names and sees replacements on retry" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var p = Project{ .id = 1 };
    defer p.deinit();
    p.state.name = try Name.fromSlice("First");
    try p.save(temp.dir, false);
    try temp.dir.writeFile(.{ .sub_path = "sounds/2.take", .data = magic });
    p.id = 3;
    p.state.name = try Name.fromSlice("Third");
    try p.save(temp.dir, false);
    var lib = Library{};
    defer lib.deinit();
    try std.testing.expectError(error.SomeSoundsUnreadable, lib.scan(temp.dir));
    try std.testing.expectEqualStrings("First", lib.find(1).?.name.items());
    try std.testing.expectEqualStrings("Third", lib.find(3).?.name.items());
    p.id = 2;
    p.state.name = try Name.fromSlice("Second");
    try p.save(temp.dir, false);
    try lib.scan(temp.dir);
    try std.testing.expectEqual(3, lib.list.items.len);
    try std.testing.expectEqualStrings("Second", lib.find(2).?.name.items());
}

test "importing a WAV names a leveled sound after its file and trims the wait before it" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    const wait = 200 * mix.frames_per_ms;
    var data = [_]f32{0} ** (2 * wait);
    @memset(data[wait..], 0.05);
    var buf: [64]u8 = undefined;
    const exported = try exportWave(temp.dir, &data, &buf);
    try temp.dir.makeDir("drop");
    var source: [96]u8 = undefined;
    try temp.dir.rename(try std.fmt.bufPrint(&source, "sounds/{s}", .{exported}), "drop/Stone hit 1.wav");
    const file = try temp.dir.realpathAlloc(std.testing.allocator, "drop/Stone hit 1.wav");
    defer std.testing.allocator.free(file);
    var lib = Library{};
    defer lib.deinit();
    try lib.import(temp.dir, file, null);
    try std.testing.expectError(error.DuplicateName, lib.import(temp.dir, file, null));
    try lib.scan(temp.dir);
    try std.testing.expectEqual(1, lib.list.items.len);
    const id = lib.named("stone HIT 1").?;
    try std.testing.expect(lib.find(id).?.shelved());
    var p = try Project.load(temp.dir, id);
    defer p.deinit();
    const block = p.state.blocks.constSlice()[0];
    try std.testing.expectEqual(0, block.at);
    try std.testing.expectEqual(data.len, p.sources.items[0].len);
    try std.testing.expectEqual(wait - 10 * mix.frames_per_ms, block.first);
    const out = try p.renderForPublication();
    defer a.free(out);
    try std.testing.expectApproxEqAbs(@as(f32, mix.active_rms_db), mix.db(mix.measure(out).rms), 0.1);
}

test "a full session with every control moved still saves, reopens and sounds the same after baking" {
    const styles = @import("sound_style.zig");
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var p = Project{};
    defer p.deinit();
    const take = try a.alloc(f32, 2000);
    for (take, 0..) |*v, i| v.* = 0.3 * @sin(mix.float(i) * 0.1);
    try p.addOwned(take, 0, 0);
    const first = &p.state.blocks.slice()[0];
    first.style = .{ .pitch = -5, .reverb = 30, .limiter = 12, .gain = 9 };
    first.reverse = true;
    const before = try p.renderForPublication();
    defer a.free(before);
    try p.bake(0);
    try std.testing.expectEqual(styles.plain.fade_in, p.state.blocks.get(0).style.fade_in);
    const after = try p.renderForPublication();
    defer a.free(after);
    for (before, after) |x, y| try std.testing.expectApproxEqAbs(x, y, 1e-3);
    while (p.state.blocks.len < mix.capacity) {
        var b = p.state.blocks.get(0);
        for (styles.knobs) |knob| b.style.set(knob.key, knob.at(0.37));
        try p.addBlock(null, b);
    }
    p.state.name = try Name.fromSlice("test_full");
    try p.save(temp.dir, false);
    var result = try Project.load(temp.dir, p.id);
    defer result.deinit();
    for (p.state.blocks.slice()) |*b| b.source = 0;
    try std.testing.expect(result.state.same(&p.state));
}

test "trimming a slowed take moves its start by what the timeline lost" {
    var p = Project{};
    defer p.deinit();
    const wait = 100 * mix.frames_per_ms;
    const data = try a.alloc(f32, 2 * wait);
    @memset(data, 0);
    @memset(data[wait..], 0.5);
    try p.addOwned(data, 1000, 0);
    const b = &p.state.blocks.slice()[0];
    b.style.speed = 50;
    const end = b.end();
    try p.trim(0);
    try std.testing.expectEqual(wait - 10 * mix.frames_per_ms, b.first);
    try std.testing.expectEqual(1000 + 2 * b.first, b.at);
    try std.testing.expectEqual(end, b.end());
    b.setTrim(data.len, 0, 0);
    b.style.bend_to = 12;
    const bent_end = b.end();
    try p.trim(0);
    try std.testing.expectApproxEqAbs(@as(f32, 5.4), b.style.bend_from, 0.001);
    try std.testing.expectEqual(bent_end, b.end());
    const trimmed = b.*;
    try p.trim(0);
    try std.testing.expectEqual(trimmed, b.*);
}

test "WAV export imports back through the device independent decoder" {
    var bytes: [256]u8 = undefined;
    var stream = std.io.fixedBufferStream(&bytes);
    try wave(&.{ 0.25, -0.5, 0 }, stream.writer());
    const out = try @import("sound_io.zig").decode(stream.getWritten());
    defer a.free(out);
    try std.testing.expectApproxEqAbs(@as(f32, -0.5), out[1], 0.0001);
}
