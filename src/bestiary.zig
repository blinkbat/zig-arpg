const std = @import("std");
const enum_fields = @import("enum_fields.zig");
const foe_kind = @import("foe_kind.zig");
const placement = @import("placement.zig");
const wardrobe = @import("wardrobe.zig");

const Kind = foe_kind.Kind;
pub const Subject = foe_kind.Behavior;
pub const subjects = std.enums.values(Subject);

pub const milestones = [_]u16{ 1, 5, 10, 20, 30, 50, 100 };
const lore_count = milestones.len - 3;

const Prose = struct {
    description: [:0]const u8 = "Description placeholder",
    weaknesses: [:0]const u8 = "Weaknesses placeholder",
    lore: [lore_count][:0]const u8 = placeholder: {
        var lines: [lore_count][:0]const u8 = undefined;
        for (&lines, 1..) |*line, i| line.* = std.fmt.comptimePrint("Lore placeholder {d}", .{i});
        break :placeholder lines;
    },
};

const entries: std.enums.EnumFieldStruct(Subject, Prose, .{}) = .{};

pub const max_text = 1024;

pub const max_lines = limit: {
    var longest: usize = 0;
    for (subjects) |subject| {
        const prose = enum_fields.at(&entries, subject);
        var lines: usize = 0;
        for ([_][]const u8{ prose.description, prose.weaknesses } ++ prose.lore) |text| {
            if (text.len > max_text) @compileError("bestiary text too long for " ++ @tagName(subject));
            lines += text.len + 2;
        }
        longest = @max(longest, lines);
    }
    break :limit longest;
};

pub const Section = struct { heading: ?[:0]const u8, text: [:0]const u8 };
pub const Sections = std.BoundedArray(Section, milestones.len - 1);

pub fn name(subject: Subject) [:0]const u8 {
    return placement.sameTag(wardrobe.Model, subject).?.fullName();
}

pub fn health(subject: Subject) u16 {
    return @import("foe.zig").tuning(whole(subject)).hp;
}

fn whole(subject: Subject) Kind {
    return placement.sameTag(Kind, subject).?;
}

// Saves count kills in units of the smallest piece.
fn pieces(kind: Kind) u16 {
    return if (kind.split()) |half| 2 * pieces(half) else 1;
}

pub const Gain = enum {
    new,
    updated,

    pub fn label(gain: Gain) [:0]const u8 {
        return switch (gain) {
            .new => "New bestiary entry",
            .updated => "Bestiary updated",
        };
    }
};

pub const Bestiary = struct {
    slain: std.enums.EnumFieldStruct(Subject, u16, 0) = .{},

    pub fn kills(b: *const Bestiary, subject: Subject) u16 {
        return enum_fields.at(&b.slain, subject).* / pieces(whole(subject));
    }

    pub fn record(b: *Bestiary, kind: Kind) ?Gain {
        const subject = Subject.of(kind);
        const before = b.stage(subject);
        enum_fields.at(&b.slain, subject).* +|= pieces(whole(subject));
        if (b.stage(subject) == before) return null;
        return if (before == 0) .new else .updated;
    }

    pub fn stage(b: *const Bestiary, subject: Subject) usize {
        const count = b.kills(subject);
        var reached: usize = 0;
        for (milestones) |needed| reached += @intFromBool(count >= needed);
        return reached;
    }

    pub fn known(b: *const Bestiary) std.BoundedArray(Subject, subjects.len) {
        var found = std.BoundedArray(Subject, subjects.len){};
        for (subjects) |subject| if (b.kills(subject) >= milestones[0]) found.appendAssumeCapacity(subject);
        return found;
    }

    pub fn sections(b: *const Bestiary, subject: Subject) Sections {
        const prose = enum_fields.at(&entries, subject);
        var all = Sections{};
        all.appendAssumeCapacity(.{ .heading = "Description", .text = prose.description });
        all.appendAssumeCapacity(.{ .heading = "Weaknesses", .text = prose.weaknesses });
        for (prose.lore, 0..) |text, i| all.appendAssumeCapacity(.{ .heading = if (i == 0) "Lore" else null, .text = text });
        all.len = @intCast(b.stage(subject) -| 1);
        return all;
    }
};

test "an entry opens on the first kill and gains one section at each milestone" {
    for (subjects) |subject| {
        var b = Bestiary{};
        var opened: usize = 0;
        for (1..milestones[milestones.len - 1] + 2) |kill| {
            const gain = b.record(whole(subject));
            const due = std.mem.indexOfScalar(u16, &milestones, @intCast(kill)) != null;
            try std.testing.expectEqual(if (!due) null else if (kill == 1) Gain.new else Gain.updated, gain);
            opened += @intFromBool(due);
            try std.testing.expectEqual(kill, b.kills(subject));
            try std.testing.expectEqual(opened - 1, b.sections(subject).len);
        }
        try std.testing.expectEqual(milestones.len, opened);
        try std.testing.expectEqualSlices(Subject, &.{subject}, b.known().constSlice());
        try std.testing.expect(name(subject).len > 0 and health(subject) > 0);
    }
}

test "a checkpoint with a partial slime tally keeps its completed kills" {
    var b = Bestiary{ .slain = .{ .slime = 7 } };
    try std.testing.expectEqual(1, b.kills(.slime));
    try std.testing.expectEqual(null, b.record(.slime_quarter));
    try std.testing.expectEqual(2, b.kills(.slime));
}

test "a full tally stays full" {
    var b = Bestiary{ .slain = .{ .pib = std.math.maxInt(u16) } };
    try std.testing.expectEqual(null, b.record(.pib));
    try std.testing.expectEqual(std.math.maxInt(u16), b.kills(.pib));
}
