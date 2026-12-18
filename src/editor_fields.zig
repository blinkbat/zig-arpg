const std = @import("std");
const world = @import("world.zig");
const ui = @import("editor_ui.zig");

const Placement = world.Placement;
const Kind = world.Kind;

pub const Field = enum {
    yaw,
    lean,
    lean_dir,
    scale,
    lift,
    seed,
    w,
    d,
    top,
    missing,
    brittle,
    spawn_time,

    pub fn label(f: Field, kind: ?Kind) [:0]const u8 {
        if (kind != null and kind.? == .ramp) switch (f) {
            .w => return "Half run",
            .d => return "Half width",
            else => {},
        };
        if (kind != null and kind.? == .fog_door and f == .w) return "Half width";
        if (kind != null and kind.?.fullExtent()) switch (f) {
            .w => return "Length",
            .d => return "Width",
            else => {},
        };
        return switch (f) {
            .yaw, .lean, .scale, .lift, .seed => ui.tagTitle(f),
            .lean_dir => "Lean direction",
            .w => "Half length",
            .d => "Half thickness",
            .top => "Height",
            .missing => "Missing stones",
            .brittle => "Flashes to break",
            .spawn_time => "Spawn time",
        };
    }

    pub fn range(f: Field, kind: ?Kind) ui.Range {
        return switch (f) {
            .yaw, .lean_dir => .{ .lo = 0, .hi = 360, .step = 1 },
            .scale => .{ .lo = world.min_scale, .hi = world.max_scale, .step = 0.01 },
            .seed => .{ .lo = 0, .hi = seed_span - 1, .step = 1 },
            .lean => bounded(kind, f, 0.5),
            .missing, .brittle => bounded(kind, f, 1),
            .spawn_time => .{ .lo = 0, .hi = @floatFromInt(std.enums.values(world.SpawnTime).len - 1), .step = 1 },
            .lift, .w, .d, .top => bounded(kind, f, 0.01),
        };
    }

    fn bounded(kind: ?Kind, f: Field, step: f32) ui.Range {
        const r = world.limits(kind.?, f.saved().?).?;
        return .{ .lo = r[0], .hi = r[1], .step = step };
    }

    // The seed gauge edits only the seed's low bits.
    const seed_span = 1 << 16;

    fn saved(f: Field) ?world.Field {
        return world.sameTag(world.Field, f);
    }

    fn forSaved(f: world.Field) ?Field {
        return switch (f) {
            .mirror, .round, .raised, .boss, .item, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far => null,
            inline else => |tag| @field(Field, @tagName(tag)),
        };
    }

    fn float(f: Field, p: *Placement) ?*f32 {
        return switch (f) {
            .yaw => &p.yaw,
            .scale => &p.scale,
            else => world.floatOf(p, f.saved() orelse return null),
        };
    }

    pub fn get(f: Field, p: Placement) f32 {
        return switch (f) {
            .yaw => @mod(p.yaw, 360),
            .lean_dir => @mod(p.lean_dir, 360),
            .scale => p.scale,
            .seed => @floatFromInt(p.seed % seed_span),
            .spawn_time => @floatFromInt(@intFromEnum(p.spawnTime())),
            else => world.numberOf(p, f.saved().?),
        };
    }

    // `Editor.editFields` wraps and clamps the float fields afterwards.
    pub fn shift(f: Field, p: *Placement, delta: f32) void {
        switch (f) {
            .yaw, .lean_dir => f.float(p).?.* = @mod(f.get(p.*) + delta, 360),
            .seed => p.seed = (p.seed - p.seed % seed_span) + @as(u64, @intFromFloat(@mod(@as(f32, @floatFromInt(p.seed % seed_span)) + delta, seed_span))),
            .missing, .brittle => world.setNumber(p, f.saved().?, f.range(p.kind).clamp(f.get(p.*) + delta)),
            .spawn_time => p.spawn_time = @enumFromInt(@as(usize, @intFromFloat(f.range(p.kind).clamp(f.get(p.*) + delta)))),
            else => f.float(p).?.* += delta,
        }
    }
};

pub fn listed(fields: []const Field, f: Field) bool {
    return std.mem.indexOfScalar(Field, fields, f) != null;
}

pub const FieldShift = struct {
    field: Field,
    delta: f32,

    pub fn apply(s: FieldShift, p: *Placement, fields: []const Field) void {
        if (listed(fields, s.field)) s.field.shift(p, s.delta);
    }
};

// Row order is the panel's; the set must match what the kind saves (`world.fieldsOf`) and bakes.
pub fn kindFields(kind: Kind) []const Field {
    return switch (kind) {
        inline else => |k| comptime ordered: {
            @setEvalBranchQuota(10_000);
            var shown = std.EnumSet(Field).initEmpty();
            if (k.turns()) shown.insert(.yaw);
            if (k.resizable()) shown.insert(.scale);
            for (world.fieldsOf(k)) |saved| {
                if (Field.forSaved(saved)) |field| shown.insert(field);
            }
            var rows: []const Field = &.{};
            for (std.enums.values(Field)) |field| {
                if (shown.contains(field)) rows = rows ++ .{field};
            }
            break :ordered rows;
        },
    };
}

pub const start_fields = [_]Field{.yaw};

test "each kind's gauges are exactly the fields it saves, turns and scales" {
    for (std.enums.values(Kind)) |kind| {
        const rows = kindFields(kind);
        errdefer std.debug.print("{s} turns={} resizable={} fields={any}\n", .{ @tagName(kind), kind.turns(), kind.resizable(), rows });
        try std.testing.expectEqual(kind.turns(), listed(rows, .yaw));
        try std.testing.expectEqual(kind.resizable(), listed(rows, .scale));
        var saved: usize = 0;
        for (world.fieldsOf(kind)) |f| {
            const field = Field.forSaved(f) orelse continue;
            saved += 1;
            try std.testing.expect(listed(rows, field));
        }
        try std.testing.expectEqual(rows.len, saved + @intFromBool(kind.turns()) + @intFromBool(kind.resizable()));
    }
}
