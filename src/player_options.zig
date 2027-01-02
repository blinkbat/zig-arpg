const std = @import("std");
const world_store = @import("world_store.zig");

const file_name = "options.json";
const max_bytes = 4 * 1024;
const gpa = std.heap.page_allocator;

pub const Options = struct {
    volume: f32 = 1,
    muted: bool = false,

    pub fn setVolume(o: *Options, volume: f32) void {
        o.volume = std.math.clamp(volume, 0, 1);
        o.muted = false;
    }

    // Loudness is heard logarithmically, so a squared gain makes the slider feel even.
    pub fn gain(o: Options) f32 {
        return if (o.muted) 0 else o.volume * o.volume;
    }
};

pub const Store = struct {
    root: ?std.fs.Dir = null,
    saved: Options = .{},
    refused: ?Options = null,

    pub fn open() Store {
        return openAt(null);
    }

    fn openAt(root: ?std.fs.Dir) Store {
        return .{ .root = root, .saved = load(root) catch |err| fallback: {
            if (err != error.FileNotFound) std.log.warn("Cannot read options ({s})", .{@errorName(err)});
            break :fallback .{};
        } };
    }

    pub fn keep(s: *Store, options: Options, editing: bool) void {
        if (editing and (s.refused orelse s.saved).muted == options.muted) return;
        if (std.meta.eql(s.refused, @as(?Options, options))) return;
        s.flush(options);
    }

    pub fn flush(s: *Store, options: Options) void {
        if (std.meta.eql(s.saved, options)) {
            s.refused = null;
            return;
        }
        s.settle(options, save(s.root, options));
    }

    fn settle(s: *Store, options: Options, result: anyerror!void) void {
        if (result) {
            s.saved = options;
            s.refused = null;
        } else |err| {
            s.refused = options;
            std.log.warn("Cannot save options ({s})", .{@errorName(err)});
        }
    }
};

fn load(root: ?std.fs.Dir) !Options {
    var dir = try world_store.storeRoot(root, false);
    defer dir.close();
    return read(dir);
}

fn save(root: ?std.fs.Dir, options: Options) !void {
    var dir = try world_store.storeRoot(root, true);
    defer dir.close();
    try write(dir, options);
}

fn read(dir: std.fs.Dir) !Options {
    const data = try dir.readFileAlloc(gpa, file_name, max_bytes);
    defer gpa.free(data);
    const parsed = try std.json.parseFromSlice(Options, gpa, data, .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var options = parsed.value;
    if (!std.math.isFinite(options.volume)) return error.InvalidVolume;
    options.volume = std.math.clamp(options.volume, 0, 1);
    return options;
}

fn write(dir: std.fs.Dir, options: Options) !void {
    try world_store.writeJsonAtomic(dir, file_name, options, max_bytes, .replace);
}

test "mute and unmute persist before leaving Options, including unmuting with the slider" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var store = Store.openAt(tmp.dir);
    var options = Options{ .volume = 0.35 };
    store.keep(options, false);
    for ([_]bool{ true, false, true }) |muted| {
        options.muted = muted;
        store.keep(options, true);
        store = Store.openAt(tmp.dir);
        try std.testing.expectEqual(options, store.saved);
        try std.testing.expectEqual(muted, store.saved.gain() == 0);
    }
    options.setVolume(0.6);
    store.keep(options, true);
    try std.testing.expectEqual(options, Store.openAt(tmp.dir).saved);
    options.setVolume(0.8);
    store.keep(options, true);
    try std.testing.expectEqual(@as(f32, 0.6), Store.openAt(tmp.dir).saved.volume);
    store.flush(options);
    try std.testing.expectEqual(options, Store.openAt(tmp.dir).saved);
}

test "volume and mute survive a restart and a damaged file is refused" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try std.testing.expectError(error.FileNotFound, read(tmp.dir));
    const chosen = Options{ .volume = 0.35, .muted = true };
    try write(tmp.dir, chosen);
    try std.testing.expectEqual(chosen, try read(tmp.dir));
    try tmp.dir.writeFile(.{ .sub_path = file_name, .data = "{\"volume\": 7, \"later\": 1}" });
    try std.testing.expectEqual(Options{}, try read(tmp.dir));
    try tmp.dir.writeFile(.{ .sub_path = file_name, .data = "{\"volume\":" });
    try std.testing.expect(std.meta.isError(read(tmp.dir)));
}

test "a new mute toggle retries a refused save without retrying every slider step" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var store = Store.openAt(tmp.dir);
    const muted = Options{ .muted = true };
    store.settle(muted, error.AccessDenied);
    store.keep(.{}, true);
    store.keep(muted, true);
    try std.testing.expectEqual(muted, Store.openAt(tmp.dir).saved);
    store.settle(.{}, error.AccessDenied);
    const quieter = Options{ .volume = 0.4 };
    store.keep(quieter, true);
    try std.testing.expectEqual(muted, Store.openAt(tmp.dir).saved);
    store.keep(quieter, false);
    try std.testing.expectEqual(quieter, Store.openAt(tmp.dir).saved);
}

test "a refused save is remembered so the next flush tries again" {
    var store = Store{};
    const chosen = Options{ .volume = 0.4 };
    store.settle(chosen, error.AccessDenied);
    try std.testing.expect(!std.meta.eql(store.saved, chosen) and std.meta.eql(store.refused.?, chosen));
    store.settle(chosen, {});
    try std.testing.expect(std.meta.eql(store.saved, chosen) and store.refused == null);
}

test "muting silences the game and keeps the volume, and moving the slider is heard again" {
    var options = Options{ .volume = 0.6, .muted = true };
    try std.testing.expectEqual(@as(f32, 0), options.gain());
    options.muted = false;
    try std.testing.expect(options.gain() > 0 and options.volume == 0.6);
    options.muted = true;
    options.setVolume(1.5);
    try std.testing.expectEqual(@as(f32, 1), options.gain());
}
