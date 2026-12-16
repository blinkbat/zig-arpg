const std = @import("std");
const rl = @import("raylib");
const render_target = @import("render_target.zig");
const driver = @import("driver.zig");
const sim_time = @import("sim_time.zig");
const world = @import("world.zig");

pub const Stage = enum { update, sim, reveal, prep, shadows, world, water, figures, fires, foes, sky, film, overlay, present };
pub const Event = enum { route_cells, foes, faded, foe_meshes, sun_cache, lamp, rebake, resized, unfocused, editor };
const stage_count = @typeInfo(Stage).@"enum".fields.len;
const event_count = @typeInfo(Event).@"enum".fields.len;
const draw_stages = std.enums.values(Stage)[@intFromEnum(Stage.prep) .. @intFromEnum(Stage.film) + 1];

const fps = driver.frames_per_second;
const budget_ns: u64 = std.time.ns_per_s / fps;
const slow_share = 1.5;
const slow_ns: u64 = @intFromFloat(slow_share * @as(f64, @floatFromInt(budget_ns)));
const steady_ticks: u8 = @intFromFloat(@round(driver.frame_dt / sim_time.tick));
const judder_window = fps;
const judder_frames = 3;
const before_slow = 2 * fps;
const before_mark = 5 * fps;
const after = fps / 2;
// Timer queries are read this many frames late, so reading them never stalls the frame.
const gpu_lag = 3;
const ring = 10 * fps;
// The oldest frame of a capture must still be in the ring when its last frame is examined.
const longest = ring - gpu_lag - 2;
pub const graph_frames = 4 * fps;
pub const mark_key: rl.KeyboardKey = .f8;

comptime {
    std.debug.assert(before_mark + after <= longest);
    std.debug.assert(judder_window + gpu_lag + 1 < ring);
}

pub const Frame = struct {
    at: u64 = 0,
    span: u64 = 0,
    cpu: [stage_count]u32 = @splat(0),
    gpu: ?[stage_count]u32 = null,
    counts: [event_count]u16 = @splat(0),
    // Null when the simulation did not run this frame.
    ticks: ?u8 = null,
    marked: bool = false,

    fn of(f: *const Frame, e: Event) u16 {
        return f.counts[@intFromEnum(e)];
    }

    fn gpuDraw(f: *const Frame) ?u64 {
        const g = f.gpu orelse return null;
        var total: u64 = 0;
        for (draw_stages) |s| total += g[@intFromEnum(s)];
        return total;
    }

    fn irregular(f: *const Frame) bool {
        const ticks = f.ticks orelse return false;
        return f.span <= slow_ns and ticks != steady_ticks;
    }
};

pub const Reason = enum { slow, judder, marked };
pub const Trigger = struct { frame: u64, reason: Reason };
const Triggers = std.BoundedArray(Trigger, 16);

pub const Capture = struct {
    first: u64,
    first_trigger: u64,
    frames: []Frame,
    triggers: Triggers,
    unlisted: u32 = 0,
    marks_before: u64 = std.math.maxInt(u64),

    fn ownsMark(c: *const Capture, n: u64, frame: *const Frame) bool {
        return frame.marked and n >= c.first_trigger and n < c.marks_before;
    }
};

pub const Verdict = struct {
    kind: enum { cpu, gpu, judder },
    stage: Stage,
    frame: u64,
    over: u64,
};

pub const Watch = struct {
    frames: [ring]Frame = @splat(.{}),
    next: u64 = 0,
    examined: u64 = 0,
    origin: u64 = 0,
    frame_start: u64 = 0,
    last_mark: u64 = 0,
    irregular_frames: usize = 0,
    juddering: bool = false,
    pending: ?Pending = null,
    found: [@typeInfo(Reason).@"enum".fields.len]u32 = @splat(0),
    worst: Frame = .{},

    const Pending = struct { first: u64, first_trigger: u64, until: u64, triggers: Triggers = .{}, unlisted: u32 = 0 };

    pub fn begin(w: *Watch, t: u64) void {
        w.* = .{ .origin = t, .frame_start = t, .last_mark = t };
    }

    fn get(w: *Watch, n: u64) *Frame {
        return &w.frames[n % ring];
    }

    fn open(w: *Watch) *Frame {
        return w.get(w.next);
    }

    pub fn lapAt(w: *Watch, stage: Stage, t: u64) void {
        const lapse: u32 = @intCast(@min(t -| w.last_mark, std.math.maxInt(u32)));
        const slot = &w.open().cpu[@intFromEnum(stage)];
        slot.* +|= lapse;
        w.last_mark = t;
    }

    pub fn count(w: *Watch, e: Event, n: usize) void {
        const slot = &w.open().counts[@intFromEnum(e)];
        slot.* +|= @intCast(@min(n, std.math.maxInt(u16)));
    }

    pub fn ticked(w: *Watch, n: usize) void {
        const f = w.open();
        f.ticks = @intCast(@min(@as(usize, f.ticks orelse 0) + n, std.math.maxInt(u8)));
    }

    pub fn mark(w: *Watch) void {
        w.open().marked = true;
    }

    pub fn closeAt(w: *Watch, t: u64, allocator: std.mem.Allocator) !?Capture {
        w.lapAt(.present, t);
        const n = w.next;
        w.open().span = t -| w.frame_start;
        w.frame_start = t;
        w.next += 1;
        w.open().* = .{ .at = t - w.origin };
        if (n < gpu_lag) return null;
        return w.examine(n - gpu_lag, allocator);
    }

    fn examine(w: *Watch, e: u64, allocator: std.mem.Allocator) !?Capture {
        w.examined = e + 1;
        const f = w.get(e);
        if (f.span > w.worst.span) w.worst = f.*;
        if (f.span > slow_ns) w.trigger(e, .slow);
        if (e >= judder_window and w.get(e - judder_window).irregular()) w.irregular_frames -= 1;
        if (f.irregular()) w.irregular_frames += 1;
        const shaky = w.irregular_frames >= judder_frames;
        if (shaky and !w.juddering) w.trigger(e, .judder);
        w.juddering = shaky;
        if (f.marked) w.trigger(e, .marked);
        const p = w.pending orelse return null;
        if (e < p.until) return null;
        return w.take(p.until, allocator, true);
    }

    pub fn flush(w: *Watch, allocator: std.mem.Allocator) !?Capture {
        while (w.examined < w.next) if (try w.examine(w.examined, allocator)) |c| return c;
        const p = w.pending orelse return null;
        return w.take(@min(p.until, w.next - 1), allocator, false);
    }

    fn take(w: *Watch, last: u64, allocator: std.mem.Allocator, continuing: bool) !?Capture {
        const p = w.pending.?;
        w.pending = null;
        const first = @max(p.first, (w.next + 1) -| ring);
        if (last < first) return null;
        const end = last + 1;
        if (continuing) {
            const tail = @max(first, p.first_trigger, end -| after);
            for (tail..end) |n| {
                if (!w.get(n).marked) continue;
                if (w.pending) |*pending| {
                    pending.until = n + after;
                } else {
                    w.pending = .{ .first = n -| before_mark, .first_trigger = n, .until = n + after };
                }
            }
        }
        const frames = try allocator.alloc(Frame, last + 1 - first);
        for (frames, first..) |*out, k| out.* = w.get(k).*;
        return .{ .first = first, .first_trigger = p.first_trigger, .frames = frames, .triggers = p.triggers, .unlisted = p.unlisted,
            .marks_before = if (w.pending) |pending| pending.first_trigger else end };
    }

    fn trigger(w: *Watch, e: u64, reason: Reason) void {
        w.found[@intFromEnum(reason)] += 1;
        const t = Trigger{ .frame = e, .reason = reason };
        const before: u64 = if (reason == .marked) before_mark else before_slow;
        if (w.pending) |*p| {
            p.first = @min(p.first, e -| before);
            p.until = @min(@max(p.until, e + after), p.first + longest);
            if (reason != .marked) p.triggers.append(t) catch {
                p.unlisted += 1;
            };
            return;
        }
        w.pending = .{ .first = e -| before, .first_trigger = e, .until = e + after };
        if (reason != .marked) w.pending.?.triggers.appendAssumeCapacity(t);
    }

    pub fn recent(w: *const Watch, out: *[graph_frames]f32) []const f32 {
        const have: usize = @intCast(@min(w.next, graph_frames));
        for (out[0..have], w.next - have..) |*ms, n| ms.* = @floatCast(nanosToMs(w.frames[n % ring].span));
        return out[0..have];
    }
};

pub fn nanosToMs(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / std.time.ns_per_ms;
}

fn nanosToSeconds(ns: u64) f64 {
    return @as(f64, @floatFromInt(ns)) / std.time.ns_per_s;
}

fn median(values: []u32) u32 {
    if (values.len == 0) return 0;
    std.mem.sort(u32, values, {}, std.sort.asc(u32));
    return values[values.len / 2];
}

pub fn verdict(c: *const Capture, t: Trigger) Verdict {
    if (t.reason == .judder) return .{ .kind = .judder, .stage = .present, .frame = t.frame, .over = 0 };
    var at: usize = @intCast(t.frame - c.first);
    if (t.reason == .marked) {
        const first: usize = @intCast((t.frame -| before_mark) -| c.first);
        const end = @min(c.frames.len, at + after + 1);
        for (c.frames[first..end], first..) |f, i| {
            if (f.span > c.frames[at].span) at = i;
        }
    }
    const f = &c.frames[at];
    const usual = c.frames[0..at];
    var scratch: [ring]u32 = undefined;
    const use_gpu_timeline = if (f.gpuDraw()) |g| g > budget_ns else false;
    var best: Verdict = .{ .kind = if (use_gpu_timeline) .gpu else .cpu, .stage = .present, .frame = c.first + at, .over = 0 };
    var most: i64 = std.math.minInt(i64);
    const stages: []const Stage = if (use_gpu_timeline) draw_stages else std.enums.values(Stage);
    for (stages) |s| {
        const i = @intFromEnum(s);
        var n: usize = 0;
        for (usual) |u| {
            const value = if (use_gpu_timeline) (if (u.gpu) |g| g[i] else continue) else u.cpu[i];
            scratch[n] = value;
            n += 1;
        }
        const now: i64 = if (use_gpu_timeline) f.gpu.?[i] else f.cpu[i];
        const grew = now - @as(i64, median(scratch[0..n]));
        if (grew > most) {
            most = grew;
            best.stage = s;
            best.over = @intCast(@max(grew, 0));
        }
    }
    return best;
}

fn writeVerdict(out: anytype, c: *const Capture, t: Trigger) !void {
    const v = verdict(c, t);
    const f = &c.frames[@intCast(v.frame - c.first)];
    const at_s = nanosToSeconds(f.at);
    switch (v.kind) {
        .judder => {
            try out.print("== judder at {d:.2} s (frame {d}): ticks per frame", .{ at_s, v.frame });
            for (c.frames[@intCast((v.frame + 1 -| judder_window) -| c.first)..@intCast(v.frame + 1 - c.first)]) |p| {
                if (p.ticks) |n| try out.print(" {d}", .{n}) else try out.writeAll(" -");
            }
            try out.print(" (steady is {d})\n", .{steady_ticks});
        },
        .cpu, .gpu => try out.print("== {s} at {d:.2} s (frame {d}): {d:.1} ms, {s} {s} {d:.1} ms over usual\n", .{
            if (t.reason == .marked) "marked, worst frame nearby" else "slow frame",
            at_s,
            v.frame,
            nanosToMs(f.span),
            if (v.kind == .gpu) "GPU timeline" else "CPU",
            if (v.kind == .cpu and v.stage == .present) "present (swap, vsync and frame-rate wait)" else @tagName(v.stage),
            nanosToMs(v.over),
        }),
    }
}

pub fn writeCapture(out: anytype, c: *const Capture) !void {
    var listed = c.triggers.constSlice();
    for (c.frames, c.first..) |*f, n| {
        while (listed.len > 0 and listed[0].frame == n) : (listed = listed[1..]) {
            try writeVerdict(out, c, listed[0]);
        }
        if (c.ownsMark(n, f)) try writeVerdict(out, c, .{ .frame = n, .reason = .marked });
    }
    if (c.unlisted > 0) try out.print("  {d} more triggers in this capture are not listed\n", .{c.unlisted});
    try out.writeAll("   frame       s      ms ticks |");
    for (std.enums.values(Stage)) |s| try out.print(" {s:>7}", .{@tagName(s)});
    try out.writeAll(" | gpu");
    for (draw_stages) |s| try out.print(" {s:>7}", .{@tagName(s)});
    try out.writeAll(" | events\n");
    listed = c.triggers.constSlice();
    for (c.frames, c.first..) |*f, n| {
        const flagged = c.ownsMark(n, f) or (listed.len > 0 and listed[0].frame == n);
        while (listed.len > 0 and listed[0].frame == n) listed = listed[1..];
        try out.print("{s}{d:>7} {d:>7.2} {d:>7.2}", .{ if (flagged) ">" else " ", n, nanosToSeconds(f.at), nanosToMs(f.span) });
        if (f.ticks) |t| try out.print(" {d:>5} |", .{t}) else try out.writeAll("     - |");
        for (f.cpu) |ns| try out.print(" {d:>7.2}", .{nanosToMs(ns)});
        try out.writeAll(" |    ");
        for (draw_stages) |s| {
            if (f.gpu) |g| try out.print(" {d:>7.2}", .{nanosToMs(g[@intFromEnum(s)])}) else try out.writeAll("       -");
        }
        try out.writeAll(" |");
        for (std.enums.values(Event)) |event| {
            const value = f.of(event);
            if (value != 0) try out.print(" {s}={d}", .{ @tagName(event), value });
        }
        try out.writeAll("\n");
    }
    try out.writeAll("\n");
}

const gl_timestamp = 0x8E28;
const gl_query_result = 0x8866;
const gl_query_result_available = 0x8867;
const gl_renderer = 0x1F01;
const gl_callconv = render_target.gl_callconv;
extern var glad_glGenQueries: ?*const fn (i32, [*]u32) callconv(gl_callconv) void;
extern var glad_glQueryCounter: ?*const fn (u32, u32) callconv(gl_callconv) void;
extern var glad_glGetQueryObjectiv: ?*const fn (u32, u32, *i32) callconv(gl_callconv) void;
extern var glad_glGetQueryObjectui64v: ?*const fn (u32, u32, *u64) callconv(gl_callconv) void;
extern var glad_glGetString: ?*const fn (u32) callconv(gl_callconv) ?[*:0]const u8;

const Queries = struct {
    const slots = gpu_lag + 1;
    const max_laps = 32;
    ids: [slots][max_laps + 1]u32 = undefined,
    laps: [slots]std.BoundedArray(Stage, max_laps) = @splat(.{}),
    frame: [slots]?u64 = @splat(null),
    whole: [slots]bool = @splat(true),

    fn init(q: *Queries) bool {
        const gen = glad_glGenQueries orelse return false;
        if (glad_glQueryCounter == null or glad_glGetQueryObjectiv == null or glad_glGetQueryObjectui64v == null) return false;
        gen(slots * (max_laps + 1), @ptrCast(&q.ids));
        return true;
    }

    fn open(q: *Queries, n: u64) void {
        const s: usize = @intCast(n % slots);
        q.laps[s] = .{};
        q.frame[s] = n;
        q.whole[s] = true;
        glad_glQueryCounter.?(q.ids[s][0], gl_timestamp);
    }

    fn stamp(q: *Queries, n: u64, stage: Stage) void {
        const s: usize = @intCast(n % slots);
        q.laps[s].append(stage) catch {
            q.whole[s] = false;
            return;
        };
        glad_glQueryCounter.?(q.ids[s][q.laps[s].len], gl_timestamp);
    }

    fn collect(q: *Queries, n: u64, f: *Frame) void {
        const s: usize = @intCast(n % slots);
        if (q.frame[s] != n or !q.whole[s]) return;
        q.frame[s] = null;
        const laps = q.laps[s].constSlice();
        var ready: i32 = 0;
        glad_glGetQueryObjectiv.?(q.ids[s][laps.len], gl_query_result_available, &ready);
        if (ready == 0) return;
        var gpu: [stage_count]u32 = @splat(0);
        var previous: u64 = 0;
        glad_glGetQueryObjectui64v.?(q.ids[s][0], gl_query_result, &previous);
        for (laps, 1..) |stage, i| {
            var now: u64 = 0;
            glad_glGetQueryObjectui64v.?(q.ids[s][i], gl_query_result, &now);
            gpu[@intFromEnum(stage)] +|= @intCast(@min(now -| previous, std.math.maxInt(u32)));
            previous = now;
        }
        f.gpu = gpu;
    }
};

pub var on = false;
var watch: Watch = .{};
var clock: std.time.Timer = undefined;
var queries: Queries = .{};
var timing_gpu = false;
var gpu_checked = false;
var log_file: ?std.fs.File = null;
var writer_pool: ?std.Thread.Pool = null;
const capture_allocator = std.heap.smp_allocator;
const CaptureQueue = std.fifo.LinearFifo(Capture, .Dynamic);
var queued = CaptureQueue.init(capture_allocator);
var queue_lock: std.Thread.Mutex = .{};
var draining = false;
var writes: std.Thread.WaitGroup = .{};
var written = std.atomic.Value(u32).init(0);
var failure_reported = std.atomic.Value(bool).init(false);

pub fn start(root: ?std.fs.Dir, map_name: []const u8) !void {
    const shots = @import("capture.zig").dir;
    var dir = try world.storeDir(root, shots, true);
    defer dir.close();
    const secs: u64 = @intCast(std.time.timestamp());
    var name_buf: [64]u8 = undefined;
    var attempt: u32 = 0;
    const file = while (true) : (attempt += 1) {
        const name = if (attempt == 0) try std.fmt.bufPrint(&name_buf, "frame-watch-{d}.log", .{secs}) else try std.fmt.bufPrint(&name_buf, "frame-watch-{d}-{d}.log", .{ secs, attempt });
        break dir.createFile(name, .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => continue,
            else => return err,
        };
    };
    errdefer file.close();
    if (!gpu_checked) timing_gpu = queries.init();
    gpu_checked = true;
    queries.frame = @splat(null);
    const day = std.time.epoch.EpochSeconds{ .secs = secs };
    const date = day.getEpochDay().calculateYearDay();
    const month = date.calculateMonthDay();
    const clock_time = day.getDaySeconds();
    const renderer_name: []const u8 = if (glad_glGetString) |get| if (get(gl_renderer)) |s| std.mem.span(s) else "unknown" else "unknown";
    try file.writer().print(
        "frame watch: map {s}, {d}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2} UTC\nwindow {d}x{d}, monitor {d} Hz, vsync on, cap {d} fps, gpu {s}, gpu timing {s}\nslow is over {d:.1} ms; judder is {d}+ frames in {d} without {d} ticks; {s} marks a moment\nGPU timeline intervals can include idle time between command submissions.\n\n",
        .{ if (map_name.len > 0) map_name else "(empty floor)", date.year, month.month.numeric(), month.day_index + 1, clock_time.getHoursIntoDay(), clock_time.getMinutesIntoHour(), clock_time.getSecondsIntoMinute(), rl.getScreenWidth(), rl.getScreenHeight(), rl.getMonitorRefreshRate(rl.getCurrentMonitor()), fps, renderer_name, if (timing_gpu) "on" else "unavailable", nanosToMs(slow_ns), judder_frames, judder_window, steady_ticks, @import("controls.zig").keyLabel(mark_key) },
    );
    clock = try std.time.Timer.start();
    writer_pool = @as(std.Thread.Pool, undefined);
    writer_pool.?.init(.{ .allocator = capture_allocator, .n_jobs = 1 }) catch {
        writer_pool = null;
    };
    log_file = file;
    written.store(0, .monotonic);
    failure_reported.store(false, .monotonic);
    watch.begin(clock.read());
    if (timing_gpu) queries.open(0);
    on = true;
}

pub fn stop() void {
    if (!on) return;
    on = false;
    const capture = if (log_file != null) closeFrame() else null;
    waitWrites();
    if (writer_pool) |*pool| pool.deinit();
    writer_pool = null;
    queued.deinit();
    queued = CaptureQueue.init(capture_allocator);
    const file = log_file orelse return;
    if (capture) |c| save(c);
    if (timing_gpu) for (watch.examined..watch.next) |n| queries.collect(n, watch.get(n));
    while (true) {
        const snapshot = watch.flush(capture_allocator) catch |err| {
            reportError("capture a frame-watch snapshot", err);
            continue;
        };
        save(snapshot orelse break);
    }
    file.writer().print("watched {d:.1} s; slow {d}, judder {d}, marked {d}; worst frame {d:.1} ms at {d:.2} s\n", .{
        nanosToSeconds(clock.read() - watch.origin),
        watch.found[@intFromEnum(Reason.slow)],
        watch.found[@intFromEnum(Reason.judder)],
        watch.found[@intFromEnum(Reason.marked)],
        nanosToMs(watch.worst.span),
        nanosToSeconds(watch.worst.at),
    }) catch |err| reportError("write the frame-watch log", err);
    file.close();
    log_file = null;
}

pub fn lap(stage: Stage) void {
    if (!on) return;
    if (timing_gpu) rl.gl.rlDrawRenderBatchActive();
    watch.lapAt(stage, clock.read());
    if (timing_gpu) queries.stamp(watch.next, stage);
}

pub fn count(e: Event, n: usize) void {
    if (on) watch.count(e, n);
}

pub fn ticked(n: usize) void {
    if (on) watch.ticked(n);
}

pub fn mark() void {
    if (on) watch.mark();
}

pub fn captures() u32 {
    return written.load(.monotonic);
}

pub fn recent(out: *[graph_frames]f32) []const f32 {
    return watch.recent(out);
}

pub fn slowMs() f32 {
    return @floatCast(nanosToMs(slow_ns));
}

pub fn budgetMs() f32 {
    return @floatCast(nanosToMs(budget_ns));
}

pub fn beginFrame() void {
    if (!on) return;
    const capture = closeFrame();
    if (timing_gpu) queries.open(watch.next);
    if (capture) |c| enqueue(c);
}

fn enqueue(c: Capture) void {
    const pool = if (writer_pool) |*p| p else return save(c);
    queue_lock.lock();
    queued.writeItem(c) catch {
        queue_lock.unlock();
        waitWrites();
        save(c);
        return;
    };
    const start_worker = !draining;
    draining = true;
    queue_lock.unlock();
    if (start_worker) pool.spawnWg(&writes, drain, .{});
}

fn drain() void {
    while (true) {
        queue_lock.lock();
        const capture = queued.readItem();
        if (capture == null) draining = false;
        queue_lock.unlock();
        save(capture orelse return);
    }
}

fn waitWrites() void {
    writes.wait();
    writes.reset();
}

fn closeFrame() ?Capture {
    const t = clock.read();
    const closing = watch.next;
    if (timing_gpu) {
        queries.stamp(closing, .present);
        if (closing >= gpu_lag) queries.collect(closing - gpu_lag, watch.get(closing - gpu_lag));
    }
    return watch.closeAt(t, capture_allocator) catch |err| {
        reportError("capture a frame-watch snapshot", err);
        return null;
    };
}

fn save(c: Capture) void {
    defer capture_allocator.free(c.frames);
    const file = log_file orelse return;
    var buffered = std.io.bufferedWriter(file.writer());
    writeCapture(buffered.writer(), &c) catch |err| return reportError("write the frame-watch log", err);
    buffered.flush() catch |err| return reportError("write the frame-watch log", err);
    _ = written.fetchAdd(1, .monotonic);
}

fn reportError(comptime operation: []const u8, err: anyerror) void {
    if (failure_reported.swap(true, .monotonic)) return;
    std.log.warn("Could not " ++ operation ++ " ({s})", .{@errorName(err)});
}

const test_frame: u64 = budget_ns;

test "the frame watch writes queued captures in chronological order" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try tmp.dir.createFile("frame-watch.log", .{ .read = true });
    defer file.close();
    log_file = file;
    defer log_file = null;
    written.store(0, .monotonic);
    defer written.store(0, .monotonic);
    writer_pool = @as(std.Thread.Pool, undefined);
    const writer = &writer_pool.?;
    writer.init(.{ .allocator = capture_allocator, .n_jobs = 1 }) catch |err| {
        writer_pool = null;
        return err;
    };
    defer {
        waitWrites();
        writer.deinit();
        writer_pool = null;
        queued.deinit();
        queued = CaptureQueue.init(capture_allocator);
    }
    var started: std.Thread.ResetEvent = .{};
    var release: std.Thread.ResetEvent = .{};
    const Block = struct {
        fn run(ready: *std.Thread.ResetEvent, done: *std.Thread.ResetEvent) void {
            ready.set();
            done.wait();
        }
    };
    try queued.ensureUnusedCapacity(3);
    try writer.spawn(Block.run, .{ &started, &release });
    defer release.set();
    started.wait();
    for (10..13) |frame| {
        const frames = try capture_allocator.alloc(Frame, 1);
        frames[0] = .{};
        enqueue(.{ .first = frame, .first_trigger = frame, .frames = frames, .triggers = .{} });
    }
    release.set();
    waitWrites();
    try std.testing.expectEqual(@as(u32, 3), captures());
    try file.seekTo(0);
    const log = try file.readToEndAlloc(std.testing.allocator, 4096);
    defer std.testing.allocator.free(log);
    var offset: usize = 0;
    inline for (10..13) |frame| {
        const row = std.fmt.comptimePrint("\n {d:>7} ", .{frame});
        offset = (std.mem.indexOfPos(u8, log, offset, row) orelse return error.MissingCapture) + row.len;
    }
}

fn steadyFrame(w: *Watch, t: *u64, span: u64, ticks: ?u8) !?Capture {
    if (ticks) |n| w.ticked(n);
    w.lapAt(.update, t.* + span / 4);
    w.lapAt(.world, t.* + span / 2);
    t.* += span;
    return w.closeAt(t.*, std.testing.allocator);
}

test "a slow frame is captured once with the seconds around it, and every stage adds up to its span" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 1000;
    w.begin(t);
    const slow_at = 150;
    var got: ?Capture = null;
    defer if (got) |c| std.testing.allocator.free(c.frames);
    for (0..slow_at + after + gpu_lag + 50) |n| {
        const span = if (n == slow_at) 40 * std.time.ns_per_ms else test_frame;
        if (try steadyFrame(w, &t, span, steady_ticks)) |c| {
            try std.testing.expect(got == null);
            got = c;
        }
    }
    const c = got.?;
    try std.testing.expectEqual(slow_at - before_slow, c.first);
    try std.testing.expectEqual(before_slow + after + 1, c.frames.len);
    try std.testing.expectEqual(1, c.triggers.len);
    try std.testing.expectEqual(Trigger{ .frame = slow_at, .reason = .slow }, c.triggers.get(0));
    for (c.frames) |f| {
        var sum: u64 = 0;
        for (f.cpu) |ns| sum += ns;
        try std.testing.expectEqual(f.span, sum);
    }
}

test "irregular tick counts at a steady frame time are judder; steady ticks are not" {
    for ([_]bool{ false, true }) |shaky| {
        const w = try std.testing.allocator.create(Watch);
        defer std.testing.allocator.destroy(w);
        var t: u64 = 0;
        w.begin(t);
        var found: usize = 0;
        for (0..400) |n| {
            const ticks: u8 = if (shaky and n >= 200 and n % 2 == 0) steady_ticks + 1 else if (shaky and n >= 200) steady_ticks - 1 else steady_ticks;
            if (try steadyFrame(w, &t, test_frame, ticks)) |c| {
                defer std.testing.allocator.free(c.frames);
                found += 1;
                try std.testing.expectEqual(Reason.judder, c.triggers.get(0).reason);
                try std.testing.expectEqual(.judder, verdict(&c, c.triggers.get(0)).kind);
            }
        }
        try std.testing.expectEqual(@as(usize, @intFromBool(shaky)), found);
    }
}

test "judder rearms as irregular frames age out across a ring wrap" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 0;
    w.begin(t);
    const first_burst = ring - 2;
    const second_burst = first_burst + judder_window + 1;
    var found: std.BoundedArray(Trigger, 2) = .{};
    for (0..second_burst + judder_frames + after + gpu_lag) |n| {
        const irregular = (n >= first_burst and n < first_burst + judder_frames) or
            (n >= second_burst and n < second_burst + judder_frames);
        const ticks = if (irregular) steady_ticks - 1 else steady_ticks;
        if (try steadyFrame(w, &t, test_frame, ticks)) |c| {
            defer std.testing.allocator.free(c.frames);
            try found.appendSlice(c.triggers.constSlice());
        }
    }
    const expected = [_]Trigger{
        .{ .frame = first_burst + judder_frames - 1, .reason = .judder },
        .{ .frame = second_burst + judder_frames - 1, .reason = .judder },
    };
    try std.testing.expectEqualSlices(Trigger, &expected, found.constSlice());
}

test "the verdict highlights the GPU timeline when its draw interval exceeds the budget" {
    var frames: [10]Frame = @splat(.{});
    for (&frames) |*f| {
        f.cpu = @splat(std.time.ns_per_ms);
        f.gpu = @as([stage_count]u32, @splat(std.time.ns_per_ms));
        f.span = test_frame;
    }
    var c = Capture{ .first = 100, .first_trigger = 101, .frames = &frames, .triggers = .{} };
    const last = Trigger{ .frame = 109, .reason = .slow };
    frames[9].cpu[@intFromEnum(Stage.present)] = 30 * std.time.ns_per_ms;
    try std.testing.expectEqual(Verdict{ .kind = .cpu, .stage = .present, .frame = 109, .over = 29 * std.time.ns_per_ms }, verdict(&c, last));
    frames[9].cpu[@intFromEnum(Stage.sim)] = 40 * std.time.ns_per_ms;
    try std.testing.expectEqual(Stage.sim, verdict(&c, last).stage);
    frames[9].gpu.?[@intFromEnum(Stage.world)] = 20 * std.time.ns_per_ms;
    try std.testing.expectEqual(Verdict{ .kind = .gpu, .stage = .world, .frame = 109, .over = 19 * std.time.ns_per_ms }, verdict(&c, last));
    frames[9].span = 50 * std.time.ns_per_ms;
    frames[9].gpu.?[@intFromEnum(Stage.world)] = std.time.ns_per_ms;
    try std.testing.expectEqual(Verdict{ .kind = .cpu, .stage = .sim, .frame = 109, .over = 39 * std.time.ns_per_ms }, verdict(&c, .{ .frame = 101, .reason = .marked }));
    var text = std.ArrayList(u8).init(std.testing.allocator);
    defer text.deinit();
    c.triggers.appendAssumeCapacity(last);
    try writeCapture(text.writer(), &c);
    try std.testing.expect(std.mem.indexOf(u8, text.items, "CPU sim 39.0 ms over usual") != null);
}

test "a mark captures its full lead-in, even inside a pending slow capture" {
    for ([_]bool{ false, true }) |slow_first| {
        const w = try std.testing.allocator.create(Watch);
        defer std.testing.allocator.destroy(w);
        var t: u64 = 0;
        w.begin(t);
        var got: ?Capture = null;
        defer if (got) |c| std.testing.allocator.free(c.frames);
        const mark_at = before_mark + 20;
        for (0..before_mark + after + 100) |n| {
            if (n == mark_at) w.mark();
            const span = if (slow_first and n == mark_at - 10) 40 * std.time.ns_per_ms else test_frame;
            if (try steadyFrame(w, &t, span, steady_ticks)) |c| got = c;
        }
        const c = got.?;
        try std.testing.expectEqual(mark_at - before_mark, c.first);
        try std.testing.expect(c.frames[before_mark].marked);
    }
}

test "a manual verdict stays within its own window in a merged capture" {
    var frames: [before_mark + after + 4]Frame = @splat(.{ .span = test_frame });
    const marked = before_mark + 1;
    frames[0].span = test_frame * 4;
    frames[marked + after + 1].span = test_frame * 5;
    frames[marked + after].span = test_frame * 2;
    const c = Capture{ .first = 100, .first_trigger = 100, .frames = &frames, .triggers = .{} };
    const result = verdict(&c, .{ .frame = c.first + marked, .reason = .marked });
    try std.testing.expectEqual(c.first + marked + after, result.frame);
}

test "the watch can stop again after a second session" {
    for (0..3) |_| {
        on = true;
        stop();
        try std.testing.expect(writes.isDone());
    }
}

test "stopping right after a mark still writes the marked moment" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 0;
    w.begin(t);
    for (0..200) |_| try std.testing.expect(try steadyFrame(w, &t, test_frame, steady_ticks) == null);
    w.mark();
    try std.testing.expect(try steadyFrame(w, &t, test_frame, steady_ticks) == null);
    const c = (try w.flush(std.testing.allocator)).?;
    defer std.testing.allocator.free(c.frames);
    try std.testing.expect(c.frames[c.frames.len - 1].marked);
    try std.testing.expectEqual(@as(u64, 200), c.first + c.frames.len - 1);
    try std.testing.expectEqual(@as(u32, 1), w.found[@intFromEnum(Reason.marked)]);
    try std.testing.expect(try w.flush(std.testing.allocator) == null);
}

test "stopping drains recent frames and puts marks after a full capture in the next capture" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 0;
    w.begin(t);
    const slow = slow_ns + 1;
    for (0..longest + 1) |_| try std.testing.expect(try steadyFrame(w, &t, slow, steady_ticks) == null);
    w.mark();
    try std.testing.expect(try steadyFrame(w, &t, slow, steady_ticks) == null);
    w.mark();
    try std.testing.expect(try steadyFrame(w, &t, test_frame, steady_ticks) == null);
    const full = (try w.flush(std.testing.allocator)).?;
    defer std.testing.allocator.free(full.frames);
    try std.testing.expectEqual(longest, full.first + full.frames.len - 1);
    const tail = (try w.flush(std.testing.allocator)).?;
    defer std.testing.allocator.free(tail.frames);
    try std.testing.expectEqualSlices(Trigger, &.{
        .{ .frame = longest + 1, .reason = .slow },
    }, tail.triggers.constSlice());
    try std.testing.expect(tail.frames[tail.frames.len - 2].marked);
    try std.testing.expect(tail.frames[tail.frames.len - 1].marked);
    try std.testing.expectEqual(longest + 2, tail.first + tail.frames.len - 1);
    try std.testing.expectEqual(longest + 2, w.found[@intFromEnum(Reason.slow)]);
    try std.testing.expect(try w.flush(std.testing.allocator) == null);
}

test "a marked frame stays visible in the log when automatic triggers fill the capture" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 0;
    w.begin(t);
    const empty: Triggers = .{};
    const mark_at = empty.capacity() + 1;
    for (0..mark_at + 1) |n| {
        if (n == mark_at) w.mark();
        try std.testing.expect(try steadyFrame(w, &t, slow_ns + 1, steady_ticks) == null);
    }
    const c = (try w.flush(std.testing.allocator)).?;
    defer std.testing.allocator.free(c.frames);
    try std.testing.expectEqual(@as(u32, 2), c.unlisted);
    var log = std.ArrayList(u8).init(std.testing.allocator);
    defer log.deinit();
    try writeCapture(log.writer(), &c);
    try std.testing.expect(std.mem.indexOf(u8, log.items, "marked, worst frame nearby") != null);
    var row: [16]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, log.items, try std.fmt.bufPrint(&row, "\n>{d:>7} ", .{mark_at})) != null);
}

test "overlapping captures log each manual mark once" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 0;
    w.begin(t);
    const first_mark = 10;
    const second_mark = first_mark + after + 1;
    var captures_written: usize = 0;
    for (0..second_mark + after + gpu_lag + 1) |n| {
        if (n == first_mark or n == second_mark) w.mark();
        if (try steadyFrame(w, &t, test_frame, steady_ticks)) |c| {
            defer std.testing.allocator.free(c.frames);
            try std.testing.expect(c.frames[first_mark - c.first].marked);
            var log = std.ArrayList(u8).init(std.testing.allocator);
            defer log.deinit();
            try writeCapture(log.writer(), &c);
            try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, log.items, "marked, worst frame nearby"));
            captures_written += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 2), captures_written);
}

test "marks at a full capture boundary retain their own lead-in and tail" {
    const w = try std.testing.allocator.create(Watch);
    defer std.testing.allocator.destroy(w);
    var t: u64 = 0;
    w.begin(t);
    const marks = [_]u64{ longest - after, longest - after + 1, longest };
    var logged: [marks.len]usize = @splat(0);
    for (0..longest + after + gpu_lag + 1) |n| {
        if (std.mem.indexOfScalar(u64, &marks, n) != null) w.mark();
        const span = if (n <= longest) slow_ns + 1 else test_frame;
        if (try steadyFrame(w, &t, span, steady_ticks)) |c| {
            defer std.testing.allocator.free(c.frames);
            for (marks, &logged) |mark_at, *occurrences| {
                if (mark_at < c.first or mark_at - c.first >= c.frames.len) continue;
                const marked = &c.frames[mark_at - c.first];
                if (!c.ownsMark(mark_at, marked)) continue;
                try std.testing.expect(c.first <= mark_at - before_mark);
                try std.testing.expect(c.first + c.frames.len - 1 >= mark_at + after);
                occurrences.* += 1;
            }
        }
    }
    try std.testing.expectEqual([_]usize{ 1, 1, 1 }, logged);
}
