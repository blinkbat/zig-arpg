const word_bits = @bitSizeOf(u64);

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

pub const Iterator = struct {
    masks: []const u64,
    word: usize = 0,
    bits: u64,

    pub fn next(it: *Iterator) ?usize {
        while (it.bits == 0) {
            it.word += 1;
            if (it.word >= it.masks.len) return null;
            it.bits = it.masks[it.word];
        }
        const bit = @ctz(it.bits);
        it.bits &= it.bits - 1;
        return it.word * word_bits + bit;
    }
};

pub fn iterate(masks: []const u64) Iterator {
    return .{ .masks = masks, .bits = if (masks.len == 0) 0 else masks[0] };
}
