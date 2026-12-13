pub const word_bits = @bitSizeOf(u64);

pub fn wordsFor(n: usize) usize {
    return (n + word_bits - 1) / word_bits;
}

pub fn set(masks: []u64, i: usize) void {
    masks[i / word_bits] |= @as(u64, 1) << @intCast(i % word_bits);
}

pub fn isSet(masks: anytype, i: usize) bool {
    const bits = @bitSizeOf(@TypeOf(masks[0]));
    return masks[i / bits] >> @intCast(i % bits) & 1 != 0;
}

fn MaskIterator(comptime intersect: bool) type {
    return struct {
        masks: []const u64,
        other: if (intersect) []const u64 else void,
        word: usize = 0,
        bits: u64 = 0,

        fn wordBits(it: *const @This()) u64 {
            const a = it.masks[it.word];
            return if (intersect) a & it.other[it.word] else a;
        }

        pub fn next(it: *@This()) ?usize {
            while (it.bits == 0) {
                it.word += 1;
                if (it.word >= it.masks.len) return null;
                it.bits = it.wordBits();
            }
            const bit = @ctz(it.bits);
            it.bits &= it.bits - 1;
            return it.word * word_bits + bit;
        }
    };
}

pub const Iterator = MaskIterator(false);

pub fn iterate(masks: []const u64) Iterator {
    var it = Iterator{ .masks = masks, .other = {} };
    if (masks.len > 0) it.bits = it.wordBits();
    return it;
}

pub fn intersections(a: []const u64, b: []const u64) MaskIterator(true) {
    @import("std").debug.assert(a.len == b.len);
    var it = MaskIterator(true){ .masks = a, .other = b };
    if (a.len > 0) it.bits = it.wordBits();
    return it;
}
