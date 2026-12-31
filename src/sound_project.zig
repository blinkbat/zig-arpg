const std = @import("std");
const mix = @import("sound_mix.zig");
const store = @import("world_store.zig");
const Bank = @import("sound_bank.zig").Bank;
const a = mix.alloc;
const Name = mix.Name;
const magic = "WTRACK1\n";
const extension = ".take";
const max_size = 256 * 1024 * 1024;
const max_header = 128 * 1024;
const Info = struct {
    name: Name,
    lanes: [mix.tracks]mix.Track,
    blocks: []const mix.Block,
    normalize: bool,
    gain: f32,
    lengths: []const u32,
};
pub const Item = struct { id: u64, name: Name };
pub const Library = struct {
    list: std.ArrayListUnmanaged(Item) = .{},
    pub fn deinit(lib: *Library) void {
        lib.list.deinit(a);
        lib.* = .{};
    }
    fn less(_: void, x: Item, y: Item) bool {
        return std.ascii.lessThanIgnoreCase(x.name.items(), y.name.items());
    }
    pub fn scan(lib: *Library, root: ?std.fs.Dir) !void {
        lib.list.clearRetainingCapacity();
        var dir = try directory(root);
        defer dir.close();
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
            const parsed = readHeader(file.reader()) catch {
                bad = true;
                continue;
            };
            defer parsed.deinit();
            try lib.list.append(a, .{ .id = id, .name = parsed.value.name });
        }
        std.mem.sort(Item, lib.list.items, {}, less);
        if (bad) return error.SomeSoundsUnreadable;
    }
};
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
fn readHeader(reader: anytype) !std.json.Parsed(Info) {
    var sig: [magic.len]u8 = undefined;
    try reader.readNoEof(&sig);
    if (!std.mem.eql(u8, &sig, magic)) return error.InvalidProject;
    const n = try reader.readInt(u32, .little);
    if (n > max_header) return error.InvalidProject;
    const bytes = try a.alloc(u8, n);
    defer a.free(bytes);
    try reader.readNoEof(bytes);
    const result = try std.json.parseFromSlice(Info, a, bytes, .{ .allocate = .alloc_always });
    errdefer result.deinit();
    const info = result.value;
    if (!@import("map_names.zig").validTitle(info.name.items()) or info.blocks.len > mix.capacity or info.lengths.len > mix.capacity or !mix.validGain(info.gain)) return error.InvalidProject;
    for (info.lanes) |lane| if (!mix.validGain(lane.gain)) return error.InvalidProject;
    for (info.lengths) |len| if (len == 0 or len > mix.limit) return error.InvalidProject;
    for (info.blocks) |b| {
        if (!b.fitsTimeline() or b.source >= info.lengths.len or !b.validSource(info.lengths[b.source])) return error.InvalidProject;
    }
    return result;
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
    pub fn add(p: *Project, data: mix.Samples, at: u32, track: u8) !void {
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
        const info = Info{ .name = p.state.name, .lanes = p.state.lanes, .blocks = blocks.constSlice(), .normalize = p.state.normalize, .gain = p.state.gain, .lengths = lengths.constSlice() };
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
        const parsed = try readHeader(file.reader());
        defer parsed.deinit();
        const info = parsed.value;
        var size = try file.getPos();
        for (info.lengths) |n| size += n * @sizeOf(f32);
        if (size > max_size or size != try file.getEndPos()) return error.InvalidProject;
        var p = Project{ .id = id };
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
    const bytes: u32 = @intCast(data.len * 2);
    try w.writeAll("RIFF");
    try w.writeInt(u32, 36 + bytes, .little);
    try w.writeAll("WAVEfmt ");
    try w.writeInt(u32, 16, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u16, 1, .little);
    try w.writeInt(u32, mix.rate, .little);
    try w.writeInt(u32, mix.rate * 2, .little);
    try w.writeInt(u16, 2, .little);
    try w.writeInt(u16, 16, .little);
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
    try p.add(try a.dupe(f32, &.{ 0.5, 0.1, -0.2 }), 3, 2);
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

test "WAV export imports back through the device independent decoder" {
    var bytes: [256]u8 = undefined;
    var stream = std.io.fixedBufferStream(&bytes);
    try wave(&.{ 0.25, -0.5, 0 }, stream.writer());
    const out = try @import("sound_io.zig").decode(stream.getWritten());
    defer a.free(out);
    try std.testing.expectApproxEqAbs(@as(f32, -0.5), out[1], 0.0001);
}
