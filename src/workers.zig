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

// Runs `job(context, first, end)` over `0..count` in bands, on the workers and this thread.
pub fn split(count: usize, band: usize, context: anytype, comptime job: fn (@TypeOf(context), usize, usize) void) void {
    if (count <= band) return job(context, 0, count);
    const workers = shared() orelse return job(context, 0, count);
    var group = std.Thread.WaitGroup{};
    var first: usize = 0;
    while (first + band < count) : (first += band) workers.spawnWg(&group, job, .{ context, first, first + band });
    job(context, first, count);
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
