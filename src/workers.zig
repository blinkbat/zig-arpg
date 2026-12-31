const std = @import("std");

var pool: std.Thread.Pool = undefined;
var state: enum { unset, ready, failed } = .unset;

// Main-thread only. Without workers, callers run their jobs inline.
pub fn shared() ?*std.Thread.Pool {
    switch (state) {
        .ready => return &pool,
        .failed => return null,
        .unset => {
            pool.init(.{ .allocator = std.heap.smp_allocator }) catch {
                state = .failed;
                return null;
            };
            state = .ready;
            return &pool;
        },
    }
}

var background_pool: std.Thread.Pool = undefined;
var background_state: @TypeOf(state) = .unset;

// Long jobs run here so that a frame waiting on `split` or `each` never picks one up. Main-thread only.
pub fn background() ?*std.Thread.Pool {
    if (background_state == .unset) {
        background_state = .ready;
        background_pool.init(.{ .allocator = std.heap.smp_allocator, .n_jobs = 3 }) catch {
            background_state = .failed;
        };
    }
    return if (background_state == .ready) &background_pool else null;
}

pub fn split(count: usize, band: usize, context: anytype, comptime job: fn (@TypeOf(context), usize, usize) void) void {
    if (count <= band) return job(context, 0, count);
    const workers = shared() orelse return job(context, 0, count);
    var group = std.Thread.WaitGroup{};
    var first: usize = 0;
    while (first + band < count) : (first += band) workers.spawnWg(&group, job, .{ context, first, first + band });
    job(context, first, count);
    workers.waitAndWork(&group);
}

// Runs a job over bands of indices while the main thread goes on. Its context must outlive finish.
pub const Aside = struct {
    group: std.Thread.WaitGroup = .{},

    pub fn start(a: *Aside, count: usize, band: usize, context: anytype, comptime job: fn (@TypeOf(context), usize, usize) void) void {
        if (count <= band) return job(context, 0, count);
        const workers = shared() orelse return job(context, 0, count);
        var first: usize = 0;
        while (first < count) : (first += band) workers.spawnWg(&a.group, job, .{ context, first, @min(count, first + band) });
    }

    pub fn finish(a: *Aside) void {
        if (shared()) |workers| workers.waitAndWork(&a.group);
    }
};

test "work set aside covers every index once by the time it finishes" {
    var hits: [100]std.atomic.Value(u8) = @splat(.init(0));
    const Mark = struct {
        fn run(marks: *[100]std.atomic.Value(u8), first: usize, end: usize) void {
            for (marks[first..end]) |*m| _ = m.fetchAdd(1, .monotonic);
        }
    };
    for ([_]usize{ 0, 1, hits.len }) |count| {
        var aside = Aside{};
        aside.start(count, 7, &hits, Mark.run);
        aside.finish();
        for (&hits, 0..) |*hit, i| try std.testing.expectEqual(@as(u8, @intFromBool(i < count)), hit.swap(0, .monotonic));
    }
}

pub fn each(count: usize, context: anytype, comptime job: fn (@TypeOf(context), usize) void) void {
    if (count == 0) return;
    if (count == 1) return job(context, 0);
    const workers = shared() orelse {
        for (0..count) |i| job(context, i);
        return;
    };
    const Queue = struct {
        count: usize,
        context: @TypeOf(context),
        next: std.atomic.Value(usize) = .init(0),

        fn run(queue: *@This()) void {
            while (true) {
                const i = queue.next.fetchAdd(1, .monotonic);
                if (i >= queue.count) return;
                job(queue.context, i);
            }
        }
    };
    var queue = Queue{ .count = count, .context = context };
    var group = std.Thread.WaitGroup{};
    for (0..@min(count - 1, workers.threads.len)) |_| workers.spawnWg(&group, Queue.run, .{&queue});
    queue.run();
    workers.waitAndWork(&group);
}

test "split covers every index once" {
    var hits: [100]std.atomic.Value(u8) = @splat(.init(0));
    const Mark = struct {
        fn run(marks: *[100]std.atomic.Value(u8), first: usize, end: usize) void {
            for (marks[first..end]) |*m| _ = m.fetchAdd(1, .monotonic);
        }
    };
    split(hits.len, 7, &hits, Mark.run);
    for (&hits) |*h| try std.testing.expectEqual(@as(u8, 1), h.load(.monotonic));
}

test "indexed workers cover every index once and honor the requested count" {
    var hits: [192]std.atomic.Value(u8) = @splat(.init(0));
    const Mark = struct {
        fn run(marks: []std.atomic.Value(u8), index: usize) void {
            _ = marks[index].fetchAdd(1, .monotonic);
        }
    };
    for ([_]usize{ 0, 1, hits.len - 1 }) |count| {
        each(count, hits[0..count], Mark.run);
        for (&hits, 0..) |*hit, i| {
            try std.testing.expectEqual(@as(u8, @intFromBool(i < count)), hit.swap(0, .monotonic));
        }
    }
}
