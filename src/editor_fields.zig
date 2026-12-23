const std = @import("std");
const placement = @import("placement.zig");
const ui = @import("editor_ui.zig");

const Placement = placement.Placement;
const Kind = placement.Kind;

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
    ricketiness,
    spawn_time,
    ai,
    light,
    light_tint,
    light_fade,
    light_round,
    light_night,
    light_sight,
    weather,
    night_weather,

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
            .yaw, .lean, .scale, .lift, .seed, .ricketiness => ui.tagTitle(f),
            .lean_dir => "Lean direction",
            .w => "Half length",
            .d => "Half thickness",
            .top => "Height",
            .missing => "Missing stones",
            .brittle => "Flashes to break",
            .spawn_time => "Spawn time",
            .ai => "AI",
            .light => "Light",
            .light_tint => "Tint",
            .light_fade => "Edge fade",
            .light_round => "Roundness",
            .light_night => "Light hours",
            .light_sight => "Night sight",
            .weather => "Day weather",
            .night_weather => "Night weather",
        };
    }

    pub fn range(f: Field, kind: ?Kind) ui.Range {
        return switch (f) {
            .yaw, .lean_dir => .{ .lo = 0, .hi = 360, .step = 1 },
            .scale => .{ .lo = placement.min_scale, .hi = placement.max_scale, .step = 0.01 },
            .seed => .{ .lo = 0, .hi = seed_span - 1, .step = 1 },
            .lean => bounded(kind, f, 0.5),
            .missing, .brittle, .ricketiness, .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight => bounded(kind, f, 1),
            .weather => .{ .lo = 0, .hi = last(placement.LocalWeather) - 1, .step = 1 },
            .night_weather => .{ .lo = 0, .hi = last(placement.LocalWeather), .step = 1 },
            .spawn_time => .{ .lo = 0, .hi = last(placement.SpawnTime), .step = 1 },
            .ai => .{ .lo = 0, .hi = last(placement.FoeAI), .step = 1 },
            .lift, .w, .d, .top => bounded(kind, f, 0.01),
        };
    }

    pub fn direct(f: Field) bool {
        return switch (f) {
            .light, .light_tint, .light_fade, .light_round, .light_night, .light_sight, .weather, .night_weather => true,
            .yaw, .lean, .lean_dir, .scale, .lift, .seed, .w, .d, .top, .missing, .brittle, .ricketiness, .spawn_time, .ai => false,
        };
    }

    pub fn valueText(f: Field, buf: []u8, step: f32, value: f32) [:0]const u8 {
        return switch (f) {
            .spawn_time => optionLabel(placement.SpawnTime, value),
            .ai => optionLabel(placement.FoeAI, value),
            .brittle => if (value == 0) "Never" else ui.valueText(buf, step, value),
            .weather, .night_weather => optionLabel(placement.LocalWeather, value),
            .light_tint => placement.light_tints[@intFromFloat(value)].name,
            .light_night => if (value == 0) "Always" else "Night only",
            .light_sight => if (value == 0) "Normal" else "Extended",
            .light => if (value == 0) "Off" else percent(buf, value),
            .ricketiness, .light_fade, .light_round => percent(buf, value),
            .yaw, .lean, .lean_dir, .scale, .lift, .seed, .w, .d, .top, .missing => ui.valueText(buf, step, value),
        };
    }

    fn last(comptime E: type) f32 {
        return @floatFromInt(std.enums.values(E).len - 1);
    }

    comptime {
        if (@intFromEnum(placement.LocalWeather.moonbeams) != std.enums.values(placement.LocalWeather).len - 1) @compileError("Day weather stops before the night-only weather, so moonbeams must stay last");
    }

    fn percent(buf: []u8, value: f32) [:0]const u8 {
        return std.fmt.bufPrintZ(buf, "{d:.0}%", .{value}) catch unreachable;
    }

    fn bounded(kind: ?Kind, f: Field, step: f32) ui.Range {
        const r = placement.limits(kind.?, f.saved().?).?;
        return .{ .lo = r[0], .hi = r[1], .step = step };
    }

    // The seed gauge edits only the seed's low bits.
    const seed_span = 1 << 16;

    fn saved(f: Field) ?placement.Field {
        return placement.sameTag(placement.Field, f);
    }

    fn forSaved(f: placement.Field) ?Field {
        return switch (f) {
            .mirror, .round, .raised, .boss, .item, .destination, .door_name, .target_door, .location_name, .crystal_name, .roll_to, .fell_from_far, .path => null,
            inline else => |tag| @field(Field, @tagName(tag)),
        };
    }

    fn float(f: Field, p: *Placement) ?*f32 {
        return switch (f) {
            .yaw => &p.yaw,
            .scale => &p.scale,
            else => placement.floatOf(p, f.saved() orelse return null),
        };
    }

    pub fn get(f: Field, p: Placement) f32 {
        return switch (f) {
            .yaw => @mod(p.yaw, 360),
            .lean_dir => @mod(p.lean_dir, 360),
            .scale => p.scale,
            .seed => @floatFromInt(p.seed % seed_span),
            inline .weather, .night_weather => |tag| @floatFromInt(@intFromEnum(@field(p, @tagName(tag)))),
            .spawn_time => @floatFromInt(@intFromEnum(p.spawnTime())),
            .ai => @floatFromInt(@intFromEnum(p.foeAI())),
            else => placement.numberOf(p, f.saved().?),
        };
    }

    // `Editor.editFields` wraps and clamps the float fields afterwards.
    pub fn shift(f: Field, p: *Placement, delta: f32) void {
        switch (f) {
            .yaw, .lean_dir => f.float(p).?.* = @mod(f.get(p.*) + delta, 360),
            .seed => p.seed = (p.seed - p.seed % seed_span) + @as(u64, @intFromFloat(@mod(@as(f32, @floatFromInt(p.seed % seed_span)) + delta, seed_span))),
            inline .weather, .night_weather => |tag| @field(p, @tagName(tag)) = f.stepped(@TypeOf(@field(p.*, @tagName(tag))), p.*, delta),
            .spawn_time => p.spawn_time = f.stepped(placement.SpawnTime, p.*, delta),
            .ai => {
                const ai = f.stepped(placement.FoeAI, p.*, delta);
                p.ai = if (ai == p.kind.spawnKind().?.defaultAI()) null else ai;
            },
            else => if (f.float(p)) |value| {
                value.* += delta;
            } else placement.setNumber(p, f.saved().?, f.range(p.kind).clamp(f.get(p.*) + delta)),
        }
    }

    fn stepped(f: Field, comptime E: type, p: Placement, delta: f32) E {
        return @enumFromInt(@as(usize, @intFromFloat(f.range(p.kind).clamp(f.get(p) + delta))));
    }

    fn optionLabel(comptime E: type, value: f32) [:0]const u8 {
        return std.enums.values(E)[@intFromFloat(value)].label();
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

// Panel order. Match the fields in placement.fieldsOf and the bake.
pub fn kindFields(kind: Kind) []const Field {
    return switch (kind) {
        inline else => |k| comptime ordered: {
            @setEvalBranchQuota(20_000);
            var shown = std.EnumSet(Field).initEmpty();
            if (k.turns()) shown.insert(.yaw);
            if (k.resizable()) shown.insert(.scale);
            for (placement.fieldsOf(k)) |saved| {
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
        for (placement.fieldsOf(kind)) |f| {
            const field = Field.forSaved(f) orelse continue;
            saved += 1;
            try std.testing.expect(listed(rows, field));
        }
        try std.testing.expectEqual(rows.len, saved + @intFromBool(kind.turns()) + @intFromBool(kind.resizable()));
    }
}
