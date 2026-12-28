pub const Grip = struct {
    hold: f32 = 0,
    lift: f32 = 0,
    pressure: f32 = 0,
    struggle: f32 = 0,
    pitch: f32 = 0,
    distance: ?f32 = null,
    size: f32 = 1,
    tuck: f32 = 0,
};

pub const Hold = struct {
    blow: u8,
    crushes: []const f32,
    let_go: f32,
    missed: f32,
    clearance: f32,
    at: *const fn (t: f32) Grip,

    pub fn crushedBetween(hold: *const Hold, before: f32, t: f32) bool {
        for (hold.crushes) |beat| if (before < beat and t >= beat) return true;
        return false;
    }
};

test "every grab holds long enough to feel, sets the hero down after the last crush and leaves an opening" {
    const std = @import("std");
    const foes = @import("foe.zig");
    var grabs: usize = 0;
    for (std.enums.values(foes.FoeKind)) |kind| {
        const f = foes.Foe.spawn(kind, .init(0, 0, 0));
        const hold = f.holdOf() orelse continue;
        const recover = f.tune().blows[hold.blow].recover;
        const last = hold.crushes[hold.crushes.len - 1];
        grabs += 1;
        try std.testing.expect(hold.crushes[0] * recover >= 0.8);
        try std.testing.expect((hold.let_go - last) * recover >= 0.5);
        try std.testing.expect((1 - hold.let_go) * recover >= 0.3);
        try std.testing.expect(hold.missed < recover);
        try std.testing.expect(hold.at(last).lift > 0.2);
        try std.testing.expectApproxEqAbs(@as(f32, 0), hold.at(hold.let_go).lift, 0.001);
    }
    try std.testing.expect(grabs > 1);
}
