const std = @import("std");
const arena = @import("arena.zig");
const editor = @import("editor.zig");
const editor_fields = @import("editor_fields.zig");
const enum_fields = @import("enum_fields.zig");
const map_placement = @import("placement.zig");
const map_settings = @import("map_settings.zig");
const ui = @import("editor_ui.zig");
const weather = @import("weather.zig");
const weather_plan = @import("weather_plan.zig");

const Editor = editor.Editor;
const Placement = map_placement.Placement;
const LocalWeather = map_placement.LocalWeather;
const Choice = weather_plan.Choice;
const Cycle = weather_plan.Cycle;
const Spell = weather_plan.Spell;
const Strength = weather_plan.Strength;

pub const Time = enum { day, night };

pub const Tuning = union(enum) {
    strength: Time,
    share: Spell,
    length,

    const Edit = struct {
        tuning: Tuning,
        value: f32,

        fn apply(edit: Edit, p: *Placement, _: []const editor_fields.Field) void {
            if (p.kind == .location) edit.tuning.write(p, edit.value);
        }
    };

    pub fn label(t: Tuning) [:0]const u8 {
        return switch (t) {
            .strength => |time| switch (time) {
                .day => "Day strength",
                .night => "Night strength",
            },
            .share => |spell| ui.tagTitle(spell),
            .length => "Spell length",
        };
    }

    pub fn range(t: Tuning) ui.Range {
        return switch (t) {
            .strength => .{ .lo = 0, .hi = @floatFromInt(std.enums.values(Strength).len - 1), .step = 1 },
            .share => .{ .lo = Cycle.share_range[0], .hi = Cycle.share_range[1], .step = 5 },
            .length => .{ .lo = Cycle.length_range[0], .hi = Cycle.length_range[1], .step = 25 },
        };
    }

    pub fn tip(t: Tuning) []const u8 {
        return switch (t) {
            .strength => "Make this weather lighter or heavier.",
            .share => "The percentage is this spell’s part of the whole cycle. Set to zero to leave it out.",
            .length => "Shorten or stretch every spell in the cycle.",
        };
    }

    fn read(t: Tuning, source: anytype) f32 {
        return switch (t) {
            .strength => |time| @floatFromInt(@intFromEnum(switch (time) {
                .day => source.weather_strength,
                .night => source.night_strength,
            })),
            .share => |spell| @floatFromInt(enum_fields.at(&source.weather_cycle.shares, spell).*),
            .length => @floatFromInt(source.weather_cycle.length),
        };
    }

    fn write(t: Tuning, source: anytype, value: f32) void {
        switch (t) {
            .strength => |time| (switch (time) {
                .day => &source.weather_strength,
                .night => &source.night_strength,
            }).* = @enumFromInt(@as(u8, @intFromFloat(value))),
            .share => |spell| enum_fields.at(&source.weather_cycle.shares, spell).* = @intFromFloat(value),
            .length => source.weather_cycle.length = @intFromFloat(value),
        }
    }

    pub fn get(t: Tuning, e: *const Editor) f32 {
        return if (e.firstPlacement()) |p| t.read(&p) else t.read(&e.map.options);
    }

    pub fn set(t: Tuning, e: *Editor, value: f32) void {
        const clamped = @round(t.range().clamp(value));
        if (e.lead() != null) return e.editFields(Edit{ .tuning = t, .value = clamped }, Edit.apply);
        var h = e.header();
        t.write(&h.options, clamped);
        e.applyHeader(h);
    }

    pub fn valueText(t: Tuning, e: *const Editor, buf: *ui.ValueBuffer) [:0]const u8 {
        return switch (t) {
            .strength => ui.tagTitle(@as(Strength, @enumFromInt(@as(u8, @intFromFloat(t.get(e)))))),
            .share => |spell| ui.percentText(buf, @round(100 * choiceOf(e, false).cycle.share(spell))),
            .length => ui.percentText(buf, t.get(e)),
        };
    }
};

pub fn choiceOf(e: *const Editor, night: bool) Choice {
    return if (e.firstPlacement()) |p| .of(&p, night) else .of(&e.map.options, night);
}

pub fn offered(e: *const Editor) bool {
    if (e.leadKind()) |kind| return kind == .location;
    return e.lead() == null and e.armed == .map_options and e.map.climate != .cave;
}

pub fn pageOpen(e: *const Editor) bool {
    return e.weather_page and offered(e);
}

pub fn previewing(e: *const Editor) bool {
    return pageOpen(e) and e.weather_preview.mode != .off and e.map.climate != .cave;
}

pub const Preview = struct {
    pub const Mode = enum {
        off,
        day,
        night,

        pub fn label(mode: Mode) [:0]const u8 {
            return ui.tagTitle(mode);
        }
    };

    const Shown = struct {
        climate: map_settings.Climate,
        choice: Choice,
        night: bool,

        fn of(e: *const Editor, night: bool) Shown {
            const local = choiceOf(e, night);
            return .{ .climate = e.map.climate, .night = night, .choice = if (local.weather == .map) .of(&e.map.options, night) else local };
        }

        fn cycles(s: Shown) bool {
            return if (s.choice.weather == .map) s.climate.cycles() else s.choice.weather.cycles();
        }
    };

    mode: Mode = .off,
    shown: ?Shown = null,
    sky: weather.Weather = .{},
    local: weather.Locations = .{},

    const seed = 0x5eed;

    pub fn advance(p: *Preview, e: *const Editor, dt: f32) void {
        const wanted = Shown.of(e, p.mode == .night);
        const pos = e.orbit.target;
        if (p.shown == null or !std.meta.eql(p.shown.?, wanted)) {
            p.shown = wanted;
            p.sky = .forClimate(wanted.climate, seed);
            p.sky.settle(pos);
            p.local = .settled(pos, p.sky, wanted.choice);
            p.local.night = wanted.night;
        }
        p.sky.advance(dt, pos);
        p.local.advance(dt, pos, p.sky, wanted.choice);
    }

    pub fn cycles(p: *const Preview) bool {
        return if (p.shown) |shown| shown.cycles() else false;
    }

    pub fn skip(p: *Preview, e: *const Editor) void {
        const shown = p.shown orelse return;
        (if (shown.choice.weather == .map) &p.sky else p.local.playing(shown.choice.weather)).skip(e.orbit.target);
    }

    pub fn title(p: *const Preview) [:0]const u8 {
        const shown = p.shown orelse return "";
        if (shown.choice.weather == .map) return p.sky.title();
        return if (shown.cycles()) p.local.layers.getPtrConst(shown.choice.weather).sky.title() else shown.choice.weather.label();
    }
};

const testing = std.testing;

fn testLocation(e: *Editor) !u32 {
    const id = try e.place(.{ .kind = .location, .x = 0, .z = 0, .shape = .{ .w = 9, .d = 8 } });
    e.select(id, false);
    return id;
}

test "weather tuning edits every selected location, or the map when none is selected, and undoes as one step" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Editor.init(null);
    defer e.deinit();
    const a = try testLocation(&e);
    const b = try testLocation(&e);
    e.select(a, true);
    try testing.expectEqual(2, e.selection.items.len);
    try e.beginGesture();
    (Tuning{ .share = .heavy_fog }).set(&e, 72.6);
    (Tuning{ .strength = .night }).set(&e, 2);
    try e.endGesture();
    for ([_]u32{ a, b }) |id| {
        try testing.expectEqual(73, e.map.get(id).?.weather_cycle.shares.heavy_fog);
        try testing.expectEqual(Strength.heavy, e.map.get(id).?.night_strength);
    }
    try testing.expectEqual(map_settings.Options{}, e.map.options);
    _ = try e.undo();
    for ([_]u32{ a, b }) |id| try testing.expectEqual(Cycle{}, e.map.get(id).?.weather_cycle);
    e.arm(.map_options);
    try testing.expect(e.lead() == null);
    (@as(Tuning, .length)).set(&e, 9000);
    try testing.expectEqual(@as(u16, Cycle.length_range[1]), e.map.options.weather_cycle.length);
    try testing.expectEqual(Cycle{}, e.map.get(a).?.weather_cycle);
}

test "the weather preview shows its choice at once, falls back through the map and leaves the map unedited" {
    const area = try arena.testArena();
    defer area.destroy();
    var e = Editor.init(null);
    defer e.deinit();
    const id = try testLocation(&e);
    const p = e.map.get(id).?;
    p.weather = .fog;
    p.weather_strength = .heavy;
    p.night_weather = .custom;
    p.weather_cycle = .{ .shares = .{ .light_rain = 50, .heavy_fog = 50 } };
    e.map.options.weather = .storm;
    e.weather_page = true;
    try testing.expect(!previewing(&e));
    const saves = e.dirty();
    const before = p.*;
    const preview = &e.weather_preview;
    preview.mode = .day;
    try testing.expect(previewing(&e));
    preview.advance(&e, 0);
    try testing.expectEqualStrings("Fog", preview.title());
    try testing.expect(!preview.cycles());
    const noon = @import("vision.zig").noon;
    const heavy = preview.local.mix(preview.sky).fogCover(noon);
    p.weather_strength = .light;
    preview.advance(&e, 0);
    const light = preview.local.mix(preview.sky).fogCover(noon);
    try testing.expect(light > 0.2 and heavy > 2 * light);
    p.weather_strength = .heavy;
    preview.mode = .night;
    preview.advance(&e, 0);
    try testing.expect(preview.cycles());
    const first = preview.title();
    preview.skip(&e);
    preview.advance(&e, 0);
    try testing.expect(!std.mem.eql(u8, first, preview.title()));
    preview.skip(&e);
    try testing.expectEqualStrings(first, preview.title());
    try testing.expectEqual(before, p.*);
    try testing.expectEqual(saves, e.dirty());
    p.weather = .map;
    preview.mode = .day;
    preview.advance(&e, 0);
    try testing.expectEqualStrings("Storm", preview.title());
    e.map.options.weather = .map;
    e.map.climate = .light_fog;
    preview.advance(&e, 0);
    try testing.expect(preview.cycles());
    e.map.climate = .cave;
    try testing.expect(pageOpen(&e) and !previewing(&e));
}
