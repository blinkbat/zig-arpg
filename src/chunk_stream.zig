const std = @import("std");
const rl = @import("raylib");
const terrain = @import("terrain.zig");
const terrain_grid = @import("terrain_grid.zig");
const workers = @import("workers.zig");
const V = rl.Vector3;

pub const chunk_size: f32 = terrain_grid.chunk_cells * terrain.cell;
pub const whole_floor = terrain_grid.whole_floor;

pub const At = struct {
    x: i16,
    z: i16,

    pub fn of(x: f32, z: f32) At {
        return .{ .x = @intFromFloat(@floor(x / chunk_size)), .z = @intFromFloat(@floor(z / chunk_size)) };
    }

    pub fn window(at: At) terrain.Window {
        const middle = terrain_grid.side / 2;
        const left: usize = @intCast(middle + @as(i32, at.x) * terrain_grid.chunk_cells);
        const top: usize = @intCast(middle + @as(i32, at.z) * terrain_grid.chunk_cells);
        return .{ .i0 = left, .i1 = left + terrain_grid.chunk_cells - 1, .j0 = top, .j1 = top + terrain_grid.chunk_cells - 1 };
    }

    pub fn distance(at: At, pos: V) f32 {
        const x = @as(f32, @floatFromInt(at.x)) * chunk_size;
        const z = @as(f32, @floatFromInt(at.z)) * chunk_size;
        return std.math.hypot(@max(0, x - pos.x, pos.x - x - chunk_size), @max(0, z - pos.z, pos.z - z - chunk_size));
    }
};

pub const Area = struct {
    x0: i16 = 0,
    z0: i16 = 0,
    columns: usize = 0,
    rows: usize = 0,

    pub fn ofFloor(hx: f32, hz: f32) Area {
        const low = At.of(-hx, -hz);
        return .{ .x0 = low.x, .z0 = low.z, .columns = across(low.x, hx), .rows = across(low.z, hz) };
    }

    fn across(low: i16, half: f32) usize {
        return @intCast(@as(i32, @intFromFloat(@ceil(half / chunk_size))) - low);
    }

    pub fn count(a: Area) usize {
        return a.columns * a.rows;
    }

    pub fn index(a: Area, at: At) ?usize {
        const x = @as(i32, at.x) - a.x0;
        const z = @as(i32, at.z) - a.z0;
        if (x < 0 or z < 0 or x >= a.columns or z >= a.rows) return null;
        return @as(usize, @intCast(z)) * a.columns + @as(usize, @intCast(x));
    }

    pub fn chunk(a: Area, i: usize) At {
        return .{ .x = a.x0 + @as(i16, @intCast(i % a.columns)), .z = a.z0 + @as(i16, @intCast(i / a.columns)) };
    }

    pub fn whole(a: Area) bool {
        const most: usize = @intFromFloat(whole_floor / chunk_size);
        return a.columns <= most and a.rows <= most;
    }
};

const farthest_sight = whole_floor / 2;
const lead: f32 = 48;
const slack: f32 = 32;

pub fn viewReach(camera: rl.Camera3D, aspect: f32, far: f32, low: f32, focus: V) f32 {
    const forward = camera.target.subtract(camera.position).normalize();
    const right = forward.crossProduct(camera.up).normalize();
    const up = right.crossProduct(forward);
    const orthographic = camera.projection == .orthographic;
    const half = if (orthographic) camera.fovy / 2 else @tan(std.math.degreesToRadians(camera.fovy) / 2);
    var reach: f32 = 0;
    for ([_]f32{ -half, half }) |tall| for ([_]f32{ -half * aspect, half * aspect }) |wide| {
        const corner = right.scale(wide).add(up.scale(tall));
        const from = if (orthographic) camera.position.add(corner) else camera.position;
        const along = if (orthographic) forward else forward.add(corner);
        const depth = if (along.y < 0) std.math.clamp((low - from.y) / along.y, 0, far) else far;
        for ([_]V{ from, from.add(along.scale(depth)) }) |end| reach = @max(reach, std.math.hypot(end.x - focus.x, end.z - focus.z));
    };
    return reach;
}

// Chunks load within `load` meters and stay until `release`, so pacing across an edge never reloads one.
pub const Ring = struct {
    pos: V,
    heading: V = .{ .x = 0, .y = 0, .z = 0 },
    sight: f32 = 0,
    load: f32,
    release: f32,
    // The view jumped past what the last ring asked for, so nothing could have loaded ahead of it.
    arrived: bool = true,

    pub fn follow(last: ?Ring, pos: V, wanted_sight: f32) Ring {
        const sight = @min(wanted_sight, farthest_sight);
        var ring = Ring{ .pos = pos, .sight = sight, .load = sight + lead, .release = sight + lead + slack };
        const before = last orelse return ring;
        const step = V.init(pos.x - before.pos.x, 0, pos.z - before.pos.z);
        const moved = step.length();
        ring.arrived = moved + sight > before.load;
        ring.heading = if (moved > 0) step.scale(1 / moved) else before.heading;
        return ring;
    }

    pub fn needs(r: Ring, at: At) bool {
        return at.distance(r.pos) <= r.sight;
    }

    pub fn keeps(r: Ring, at: At) bool {
        return at.distance(r.pos) <= r.release;
    }

    pub fn rank(r: Ring, at: At) f32 {
        const x = (@as(f32, @floatFromInt(at.x)) + 0.5) * chunk_size - r.pos.x;
        const z = (@as(f32, @floatFromInt(at.z)) + 0.5) * chunk_size - r.pos.z;
        const far = std.math.hypot(x, z);
        const ahead = if (far == 0) 0 else (x * r.heading.x + z * r.heading.z) / far;
        return at.distance(r.pos) - 0.5 * chunk_size * ahead;
    }

    pub fn missing(r: Ring, area: Area, held: anytype, out: *std.ArrayListUnmanaged(At), gpa: std.mem.Allocator) !void {
        out.clearRetainingCapacity();
        const low = At.of(r.pos.x - r.load, r.pos.z - r.load);
        const high = At.of(r.pos.x + r.load, r.pos.z + r.load);
        var z = low.z;
        while (z <= high.z) : (z += 1) {
            var x = low.x;
            while (x <= high.x) : (x += 1) {
                const at = At{ .x = x, .z = z };
                if (area.index(at) == null or at.distance(r.pos) > r.load or held.has(at)) continue;
                try out.append(gpa, at);
            }
        }
        std.mem.sort(At, out.items, r, struct {
            fn before(ring: Ring, a: At, b: At) bool {
                return ring.rank(a) < ring.rank(b);
            }
        }.before);
    }
};

// Builds chunks on the background workers. Every method belongs to the main thread, and `build` may only read what
// `source` points at. Call `cancel` before that data changes or goes away.
pub fn Loader(comptime Source: type, comptime Result: type, comptime build: fn (Source, At) anyerror!Result, comptime release: fn (*Result) void) type {
    return struct {
        const Self = @This();
        const in_flight = 6;
        const Slot = struct {
            at: At = .{ .x = 0, .z = 0 },
            state: enum { free, busy } = .free,
            result: anyerror!Result = error.ChunkPending,
            done: std.Thread.ResetEvent = .{},

            fn run(slot: *Slot, source: Source) void {
                slot.result = build(source, slot.at);
                slot.done.set();
            }
        };
        pub const Built = struct { at: At, result: anyerror!Result };

        slots: [in_flight]Slot = @splat(.{}),

        pub fn building(l: *const Self, at: At) bool {
            for (&l.slots) |*slot| if (slot.state == .busy and std.meta.eql(slot.at, at)) return true;
            return false;
        }

        pub fn idle(l: *const Self) bool {
            for (&l.slots) |*slot| if (slot.state == .free) return true;
            return false;
        }

        pub fn request(l: *Self, source: Source, wanted: []const At) void {
            var free: usize = 0;
            for (wanted) |at| {
                if (l.building(at)) continue;
                while (free < in_flight and l.slots[free].state == .busy) free += 1;
                if (free == in_flight) return;
                l.start(&l.slots[free], source, at);
            }
        }

        fn start(_: *Self, slot: *Slot, source: Source, at: At) void {
            slot.* = .{ .at = at, .state = .busy };
            const pool = workers.background() orelse return slot.run(source);
            pool.spawn(Slot.run, .{ slot, source }) catch slot.run(source);
        }

        pub fn take(l: *Self) ?Built {
            for (&l.slots) |*slot| {
                if (slot.state == .busy and slot.done.isSet()) return finish(slot);
            }
            return null;
        }

        pub fn now(l: *Self, source: Source, at: At) anyerror!Result {
            for (&l.slots) |*slot| if (slot.state == .busy and std.meta.eql(slot.at, at)) {
                slot.done.wait();
                return finish(slot).result;
            };
            return build(source, at);
        }

        fn finish(slot: *Slot) Built {
            defer slot.* = .{};
            return .{ .at = slot.at, .result = slot.result };
        }

        pub fn cancel(l: *Self) void {
            for (&l.slots) |*slot| {
                if (slot.state == .free) continue;
                slot.done.wait();
                if (slot.result) |*result| release(result) else |_| {}
                slot.* = .{};
            }
        }
    };
}

pub const Budget = struct {
    left: usize,

    pub const per_frame = 2 * 1024 * 1024;
    pub var granted: usize = 0;

    // One per frame. Every stream takes from the same one.
    pub fn frame() Budget {
        return .{ .left = per_frame };
    }

    pub const unlimited = Budget{ .left = std.math.maxInt(usize) };

    pub fn take(b: *Budget, wanted: usize) usize {
        const given = @min(b.left, wanted);
        b.left -= given;
        granted += given;
        return given;
    }
};

test "floor chunks line up with the world origin on every map size" {
    for ([_]f32{ 27, 32, 128, 256, 512 }) |half| {
        const area = Area.ofFloor(half, 40);
        try std.testing.expectEqual(3 + 1, area.rows);
        for ([_]f32{ -half, -0.5, 0, half - 0.5 }) |x| {
            const at = At.of(x, 0);
            const i = area.index(at).?;
            try std.testing.expectEqual(at, area.chunk(i));
            try std.testing.expect(at.window().containsCell(terrain.cellAt(x + 0.25, 0.25).?));
        }
        try std.testing.expectEqual(null, area.index(At.of(half + chunk_size, 0)));
        try std.testing.expectEqual(half <= 128, area.whole());
    }
}

test "a ring lists missing chunks nearest first and favors the way the hero walks" {
    const Held = struct {
        fn has(_: @This(), at: At) bool {
            return at.x == 0 and at.z == 0;
        }
    };
    var out = std.ArrayListUnmanaged(At){};
    defer out.deinit(std.testing.allocator);
    const ring = Ring{ .pos = .init(16, 0, 16), .heading = .init(1, 0, 0), .load = 40, .release = 72 };
    try ring.missing(.ofFloor(512, 512), Held{}, &out, std.testing.allocator);
    try std.testing.expectEqual(At{ .x = 1, .z = 0 }, out.items[0]);
    for (out.items) |at| try std.testing.expect(!(at.x == 0 and at.z == 0) and at.distance(ring.pos) <= ring.load);
    for (out.items) |at| try std.testing.expect(ring.keeps(at));
    try std.testing.expect(!ring.keeps(.{ .x = 3, .z = 0 }));
}

test "a ring looks ahead of steady movement and arrives after a jump or a wider view" {
    const first = Ring.follow(null, .init(0, 0, 0), 40);
    try std.testing.expect(first.arrived and first.load == 88 and first.release == 120);
    const walked = Ring.follow(first, .init(0.2, 1, 0), 40);
    try std.testing.expect(!walked.arrived);
    try std.testing.expectEqual(V.init(1, 0, 0), walked.heading);
    try std.testing.expectEqual(walked.heading, Ring.follow(walked, walked.pos, 40).heading);
    try std.testing.expect(!Ring.follow(first, .init(48, 0, 0), 40).arrived);
    try std.testing.expect(Ring.follow(first, .init(49, 0, 0), 40).arrived);
    try std.testing.expect(Ring.follow(first, first.pos, 89).arrived);
    try std.testing.expectEqual(farthest_sight, Ring.follow(first, first.pos, 1000).sight);
}

test "the view reach encloses every point a camera shows above the lowest ground" {
    const play_camera = @import("play_camera.zig");
    const focus = V.init(7, 2, -3);
    for (play_camera.screen_aspects) |aspect| {
        const camera = play_camera.at(focus, play_camera.viewHeight(aspect));
        const reach = viewReach(camera, aspect, 1000, -6, focus);
        const forward = camera.target.subtract(camera.position).normalize();
        const right = forward.crossProduct(camera.up).normalize();
        const up = right.crossProduct(forward);
        for (0..9) |i| for (0..9) |j| {
            const wide = (@as(f32, @floatFromInt(i)) / 4 - 1) * camera.fovy * aspect / 2;
            const tall = (@as(f32, @floatFromInt(j)) / 4 - 1) * camera.fovy / 2;
            const from = camera.position.add(right.scale(wide)).add(up.scale(tall));
            for ([_]f32{ -6, 0, 4, 9 }) |y| {
                const seen = from.add(forward.scale((y - from.y) / forward.y));
                try std.testing.expect(std.math.hypot(seen.x - focus.x, seen.z - focus.z) <= reach + 0.001);
            }
        };
        try std.testing.expect(reach < farthest_sight);
    }
    const portrait = play_camera.Portrait{ .eye = V.init(11, 2.3, 0), .target = V.init(0, 1.45, 0) };
    try std.testing.expect(viewReach(portrait.camera(2), 2, 1000, 0, portrait.target) > farthest_sight);
}

test "a loader builds each wanted chunk once and releases what it cancels" {
    const Build = struct {
        var released = std.atomic.Value(usize).init(0);

        fn run(scale: i32, at: At) anyerror!i32 {
            return if (at.x < 0) error.OutOfMemory else scale * at.x;
        }

        fn drop(_: *i32) void {
            _ = released.fetchAdd(1, .monotonic);
        }
    };
    var loader = Loader(i32, i32, Build.run, Build.drop){};
    const wanted = [_]At{ .{ .x = 1, .z = 0 }, .{ .x = 2, .z = 0 }, .{ .x = -1, .z = 0 } };
    try std.testing.expect(loader.idle());
    loader.request(10, &wanted);
    loader.request(10, &wanted);
    try std.testing.expectEqual(10, try loader.now(10, wanted[0]));
    try std.testing.expect(!loader.building(wanted[0]) and loader.building(wanted[1]));
    try std.testing.expectError(error.OutOfMemory, loader.now(10, wanted[2]));
    try std.testing.expectEqual(50, try loader.now(10, .{ .x = 5, .z = 0 }));
    loader.cancel();
    try std.testing.expectEqual(1, Build.released.load(.monotonic));
    try std.testing.expect(loader.take() == null);
}
