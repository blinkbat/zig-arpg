const std = @import("std");

pub const allocator = std.heap.smp_allocator;

pub fn List(comptime T: type) type {
    return struct {
        const Self = @This();

        buffer: []T = &.{},
        len: usize = 0,

        pub fn deinit(l: *Self) void {
            allocator.free(l.buffer);
            l.* = .{};
        }

        pub fn clear(l: *Self) void {
            l.len = 0;
        }

        pub fn slice(l: *Self) []T {
            return l.buffer[0..l.len];
        }

        pub fn constSlice(l: *const Self) []const T {
            return l.buffer[0..l.len];
        }

        pub fn get(l: *const Self, i: usize) T {
            return l.constSlice()[i];
        }

        pub fn unusedCapacitySlice(l: *Self) []T {
            return l.buffer[l.len..];
        }

        pub fn reserve(l: *Self, extra: usize) void {
            const needed = l.len + extra;
            if (needed <= l.buffer.len) return;
            const grown = allocator.alloc(T, @max(needed, l.buffer.len + l.buffer.len / 2, 8)) catch @panic("Out of memory for a map list");
            @memcpy(grown[0..l.len], l.constSlice());
            allocator.free(l.buffer);
            l.buffer = grown;
        }

        pub fn add(l: *Self, item: T) void {
            l.reserve(1);
            l.buffer[l.len] = item;
            l.len += 1;
        }

        pub fn append(l: *Self, item: T) error{Overflow}!void {
            l.add(item);
        }

        pub fn appendSlice(l: *Self, items: []const T) void {
            l.reserve(items.len);
            @memcpy(l.buffer[l.len..][0..items.len], items);
            l.len += items.len;
        }

        pub fn resize(l: *Self, len: usize, fresh: T) void {
            if (len > l.len) {
                l.reserve(len - l.len);
                @memset(l.buffer[l.len..len], fresh);
            }
            l.len = len;
        }

        pub fn swapRemove(l: *Self, i: usize) T {
            const removed = l.get(i);
            l.len -= 1;
            l.buffer[i] = l.buffer[l.len];
            return removed;
        }

        pub fn clone(l: *const Self) Self {
            var copy = Self{};
            copy.appendSlice(l.constSlice());
            return copy;
        }
    };
}

pub fn hold(comptime T: type, held: *[]T, count: usize, fresh: T) void {
    if (held.len >= count) return;
    const wider = allocator.alloc(T, count) catch @panic("Out of memory for a map list");
    @memcpy(wider[0..held.len], held.*);
    @memset(wider[held.len..], fresh);
    allocator.free(held.*);
    held.* = wider;
}

pub const Flags = struct {
    masks: std.ArrayListUnmanaged(u64) = .{},

    const word_bits = @bitSizeOf(u64);
    pub const empty: Flags = .{};

    pub fn deinit(f: *Flags) void {
        f.masks.deinit(allocator);
        f.* = .{};
    }

    pub fn clear(f: *Flags) void {
        f.masks.clearRetainingCapacity();
    }

    pub inline fn isSet(f: *const Flags, i: usize) bool {
        const word = i / word_bits;
        return word < f.masks.items.len and f.masks.items[word] >> @intCast(i % word_bits) & 1 != 0;
    }

    pub fn set(f: *Flags, i: usize) void {
        const word = i / word_bits;
        if (word >= f.masks.items.len) f.masks.appendNTimes(allocator, 0, word + 1 - f.masks.items.len) catch @panic("Out of memory for map flags");
        f.masks.items[word] |= @as(u64, 1) << @intCast(i % word_bits);
    }

    pub fn unset(f: *Flags, i: usize) void {
        if (!f.isSet(i)) return;
        f.masks.items[i / word_bits] &= ~(@as(u64, 1) << @intCast(i % word_bits));
    }

    pub fn setValue(f: *Flags, i: usize, value: bool) void {
        if (value) f.set(i) else f.unset(i);
    }

    pub fn count(f: *const Flags) usize {
        var n: usize = 0;
        for (f.masks.items) |mask| n += @popCount(mask);
        return n;
    }

    // Ends at the last set word, so equal flags read alike however far their storage once grew.
    pub fn words(f: *const Flags) []const u64 {
        return std.mem.trimRight(u64, f.masks.items, &.{0});
    }

    pub fn eql(a: *const Flags, b: *const Flags) bool {
        return std.mem.eql(u64, a.words(), b.words());
    }

    pub fn clone(f: *const Flags) Flags {
        return .{ .masks = f.masks.clone(allocator) catch @panic("Out of memory for map flags") };
    }

    pub fn iterator(f: *const Flags) Iterator {
        return .{ .flags = f };
    }

    // Bits already passed may change while iterating.
    pub const Iterator = struct {
        flags: *const Flags,
        word: usize = 0,
        bits: ?u64 = null,

        pub fn next(it: *Iterator) ?usize {
            const masks = it.flags.masks.items;
            while (it.word < masks.len) : (it.word += 1) {
                const bits = it.bits orelse masks[it.word];
                if (bits != 0) {
                    it.bits = bits & (bits - 1);
                    return it.word * word_bits + @ctz(bits);
                }
                it.bits = null;
            }
            return null;
        }
    };
};

test "a list keeps its items while it grows, shrinks and clones" {
    var l = List(usize){};
    defer l.deinit();
    for (0..1000) |i| l.add(i);
    for (l.constSlice(), 0..) |held, i| try std.testing.expectEqual(i, held);
    var copy = l.clone();
    defer copy.deinit();
    try std.testing.expectEqual(3, l.swapRemove(3));
    try std.testing.expectEqual(999, l.get(3));
    try std.testing.expectEqual(3, copy.get(3));
    l.clear();
    l.resize(4, 7);
    try std.testing.expectEqualSlices(usize, &.{ 7, 7, 7, 7 }, l.constSlice());
}

test "flags agree with a static bit set past their first word" {
    var prng = std.Random.DefaultPrng.init(9);
    var expected = std.StaticBitSet(400).initEmpty();
    var flags = Flags{};
    defer flags.deinit();
    for (0..300) |_| {
        const i = prng.random().uintLessThan(usize, 400);
        const on = prng.random().boolean();
        expected.setValue(i, on);
        flags.setValue(i, on);
    }
    for (0..400) |i| try std.testing.expectEqual(expected.isSet(i), flags.isSet(i));
    try std.testing.expectEqual(expected.count(), flags.count());
    var a = expected.iterator(.{});
    var b = flags.iterator();
    while (a.next()) |i| try std.testing.expectEqual(@as(?usize, i), b.next());
    try std.testing.expectEqual(null, b.next());
    var copy = flags.clone();
    defer copy.deinit();
    try std.testing.expect(copy.eql(&flags));
    copy.set(4000);
    try std.testing.expect(!copy.eql(&flags) and !flags.eql(&copy));
}
