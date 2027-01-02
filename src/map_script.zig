const std = @import("std");
const map_names = @import("map_names.zig");
const map_records = @import("map_records.zig");
const allocator = std.heap.page_allocator;
const sameLabel = map_names.sameLabel;

pub const Id = u32;
pub const max_lines = 96;
pub const max_triggers = 48;
pub const max_flags = 32;

pub fn List(comptime T: type, comptime capacity: usize) type {
    return struct {
        pub const max = capacity;
        values: std.BoundedArray(T, capacity) = .{ .buffer = @splat(std.mem.zeroes(T)) },

        const Self = @This();
        const Wire = if (T == u8) []const u8 else []const T;

        pub fn items(self: *const Self) Wire {
            return self.values.constSlice();
        }

        pub fn full(self: *const Self) bool {
            return self.values.len == capacity;
        }

        fn sameScriptList(a: *const Self, b: *const Self) bool {
            return Script.sameRows(a.items(), b.items());
        }

        pub fn holding(source: anytype) Self {
            comptime if (@typeInfo(@FieldType(@TypeOf(source), "buffer")).array.len > capacity) @compileError("the list is shorter than its source");
            var list = Self{};
            list.values.appendSliceAssumeCapacity(source.constSlice());
            return list;
        }

        pub fn fromSlice(data: Wire) !Self {
            var list = Self{};
            list.values.appendSlice(data) catch return error.LengthMismatch;
            return list;
        }

        pub fn jsonStringify(self: *const Self, writer: anytype) !void {
            try writer.write(self.items());
        }

        pub fn jsonParse(gpa: std.mem.Allocator, scanner: anytype, options: std.json.ParseOptions) !Self {
            var list = Self{};
            if (T == u8 and try scanner.peekNextTokenType() == .string) {
                list = try fromSlice(try std.json.innerParse(Wire, gpa, scanner, options));
            } else {
                list.values.len = @intCast(try @import("saved_slots.zig").readArray(T, &list.values.buffer, gpa, scanner, options));
            }
            if (T == u8 and !@import("calc.zig").validText(list.items())) return error.UnexpectedToken;
            return list;
        }
    };
}

pub const Label = List(u8, 64);
pub const LocationName = List(u8, map_names.name_capacity);
comptime {
    if (LocationName.max > Label.max) @compileError("Area titles must fit the title banner");
}
pub const Prose = List(u8, 512);
pub const Caption = List(u8, 112);
pub const max_text = @max(Label.max, Prose.max, Caption.max);
pub const Portrait = enum { none, hero, pib, golem, bloat, slime, regal_slime, spine_spitter, bird, rat, luido, wunda, wolf, bandit_lord };

pub const Choice = struct {
    text: Caption = .{},
    next: Id = 0,
    set_flag: Id = 0,
    conditions: Conditions = .{},
};
pub const Choices = List(Choice, 4);

pub const Line = struct {
    id: Id = 0,
    dialog: Id = 0,
    name: Label = .{},
    speaker: Label = .{},
    portrait: Portrait = .none,
    portrait_version: ?Id = null,
    // The line's own speaker and portrait stay as a fallback for a speaker missing from the library.
    saved_speaker: ?struct { id: Id, portrait: enum { speaker, line } = .speaker } = null,
    text: Prose = .{},
    next: Id = 0,
    choices: Choices = .{},

    pub fn opens(line: *const Line) bool {
        return line.dialog == 0;
    }

    pub fn root(line: *const Line) Id {
        return if (line.opens()) line.id else line.dialog;
    }

    pub fn canRunOut(line: *const Line) bool {
        for (line.choices.items()) |*choice| if (choice.conditions.items().len == 0) return false;
        return true;
    }
};

// Speakers in assets/portraits.json. Their ids are never reused.
pub const wanderer: Id = 1;
pub const nikol: Id = std.math.maxInt(u31);

fn thought(comptime text: []const u8) Line {
    return said("Wanderer", .hero, wanderer, text);
}

fn said(comptime name: []const u8, portrait: Portrait, speaker: Id, comptime text: []const u8) Line {
    return .{ .speaker = label(name), .portrait = portrait, .saved_speaker = .{ .id = speaker }, .text = comptime Prose.fromSlice(text) catch unreachable };
}

pub const bridge_thought = thought("I bet I could fell this tree with a weapon...");
pub const hook_thought = thought("This looks sturdy, like something could hook into it.");
pub const dark_hook_thought = thought("It's too dark right now to see where this goes...");
pub const vines_thought = thought("Dense vines block the way. Hmm...");
pub const ricochet_thought = thought("I bet an arrow from the right angle would bounce right off this.");
pub const chain_thought = thought("This chain is pulled tight. It's holding a lot of weight.");
pub const unlit_thought = thought("Seems like a fire source would light this up.");
pub const gate_thought = thought("This won't open from this side.");
pub const robbery_line = said("Nikol", .bandit_lord, nikol, "Ahh, now what was this chump carryin'?");

pub const Event = enum {
    new_game,
    first_movement,
    map_start,
    enter_location,
    interact,
    conditions_match,
    boulders_landed,
    chest_opened,
    exit_location,
    line_shown,

    pub const LocationKind = enum { none, placement, named };

    pub fn locationKind(event: Event) LocationKind {
        return switch (event) {
            .enter_location, .exit_location, .interact, .chest_opened => .named,
            .boulders_landed => .placement,
            .new_game, .first_movement, .map_start, .conditions_match, .line_shown => .none,
        };
    }

    pub fn usesLocation(event: Event) bool {
        return event.locationKind() != .none;
    }

    pub fn oneShot(event: Event) bool {
        return switch (event) {
            .new_game, .first_movement, .map_start => true,
            .enter_location, .exit_location, .interact, .conditions_match, .boulders_landed, .chest_opened, .line_shown => false,
        };
    }

    pub fn hasLocationBoundary(event: Event) bool {
        return event == .enter_location or event == .exit_location;
    }
};

const areas = @import("areas.zig");
pub const LocationEdge = areas.Direction;

pub const TargetKind = enum { flag, dialog, line, none };
pub const ConditionKind = enum {
    flag_on,
    flag_off,
    finished_dialog,

    pub fn targetKind(kind: ConditionKind) TargetKind {
        return switch (kind) {
            .flag_on, .flag_off => .flag,
            .finished_dialog => .dialog,
        };
    }
};
pub const Condition = struct {
    kind: ConditionKind = .flag_on,
    target: Id = 0,

    pub fn setKind(condition: *Condition, kind: ConditionKind) void {
        if (condition.kind != kind) condition.* = .{ .kind = kind };
    }
};
pub const Conditions = List(Condition, 6);

pub const Shop = enum { luido };

pub const ActionKind = enum {
    open_dialog,
    set_flag,
    clear_flag,
    wait,
    clear_equipment,
    collapse_boulders,
    face_boulders,
    collect_chest_item,
    wake_hero,
    show_title,
    open_shop,

    pub const Parameter = enum { line, flag, delay, boulder_location, title, shop, none };

    pub fn parameter(kind: ActionKind) Parameter {
        return switch (kind) {
            .open_dialog => .line,
            .set_flag, .clear_flag => .flag,
            .wait => .delay,
            .collapse_boulders, .face_boulders => .boulder_location,
            .show_title => .title,
            .open_shop => .shop,
            .clear_equipment, .collect_chest_item, .wake_hero => .none,
        };
    }

    pub fn targetKind(kind: ActionKind) TargetKind {
        return switch (kind.parameter()) {
            .line => .line,
            .flag => .flag,
            .delay, .boulder_location, .title, .shop, .none => .none,
        };
    }

    pub fn usesBoulders(kind: ActionKind) bool {
        return kind.parameter() == .boulder_location;
    }

    pub fn runsInDialogue(kind: ActionKind) bool {
        return switch (kind) {
            .set_flag, .clear_flag, .wait => true,
            .open_dialog, .clear_equipment, .collapse_boulders, .face_boulders, .collect_chest_item, .wake_hero, .show_title, .open_shop => false,
        };
    }
};
pub const Action = struct {
    kind: ActionKind = .open_dialog,
    target: Id = 0,
    seconds: u8 = 1,
    text: Label = .{},
    location: LocationName = .{},
    use_trigger_location: ?bool = null,
    shop: ?Shop = null,

    pub fn isConfigured(action: *const Action, s: *const Script, event: Event, boulder_location: ?u32) bool {
        return switch (action.kind.parameter()) {
            .delay => action.seconds > 0,
            .line, .flag => action.target != 0 and s.validTarget(action.kind.targetKind(), action.target),
            .boulder_location => boulder_location != null,
            .shop => action.shop != null,
            .title => action.text.items().len != 0,
            .none => action.kind != .collect_chest_item or event == .chest_opened,
        };
    }

    pub fn boulderLocation(action: *const Action, rule: *const Trigger) []const u8 {
        if (action.location.items().len != 0) return action.location.items();
        return if (action.use_trigger_location orelse true) rule.locationName() else "";
    }
};
pub const Trigger = struct {
    const action_limit = 8;

    id: Id = 0,
    name: Label = .{},
    event: Event = .enter_location,
    location: LocationName = .{},
    edge: ?LocationEdge = null,
    settle_ms: ?u16 = null,
    line: ?Id = null,
    enabled: bool = true,
    repeat: bool = false,
    priority: i8 = 0,
    hold_for_boulders: bool = false,
    conditions: Conditions = .{},
    actions: List(Action, action_limit) = .{},

    pub fn locationName(rule: *const Trigger) []const u8 {
        return if (rule.event.usesLocation()) rule.location.items() else "";
    }

    pub fn canSchedule(rule: *const Trigger, has_location: bool) bool {
        return rule.enabled and (!rule.event.usesLocation() or has_location) and
            (rule.event != .conditions_match or rule.conditions.items().len != 0) and
            (rule.event != .line_shown or rule.line != null);
    }

    pub fn tracksBoundary(rule: *const Trigger) bool {
        return rule.event == .exit_location or (rule.event == .enter_location and (rule.edge != null or (rule.settle_ms orelse 0) > 0));
    }

    pub fn settleSeconds(rule: *const Trigger) f32 {
        return @as(f32, @floatFromInt(rule.settle_ms orelse 0)) / std.time.ms_per_s;
    }

    fn locationLinks(rule: *const Trigger, name: []const u8) struct { event: bool = false, actions: std.StaticBitSet(action_limit) = .initEmpty() } {
        if (name.len == 0) return .{};
        var actions = std.StaticBitSet(action_limit).initEmpty();
        for (rule.actions.items(), 0..) |*a, i| {
            if (a.kind.usesBoulders() and sameLabel(a.location.items(), name)) actions.set(i);
        }
        return .{ .event = sameLabel(rule.location.items(), name), .actions = actions };
    }

    pub fn linkedTo(rule: *const Trigger, name: []const u8) bool {
        const links = rule.locationLinks(name);
        return links.event or links.actions.count() != 0;
    }

    pub fn renameLocation(rule: *Trigger, old: []const u8, name: LocationName) void {
        const links = rule.locationLinks(old);
        if (links.event) rule.location = name;
        var actions = links.actions.iterator(.{});
        while (actions.next()) |i| {
            const a = &rule.actions.values.slice()[i];
            a.location = name;
            a.use_trigger_location = if (name.items().len == 0) false else null;
        }
    }
};

pub const Flag = struct { id: Id = 0, name: Label = .{} };
pub const Record = enum {
    dialog_line,
    trigger,
    script_flag,
    script_ids,

    const row_kinds = blk: {
        var list: []const Record = &.{};
        for (std.enums.values(Record)) |kind| {
            if (kind != .script_ids) list = list ++ .{kind};
        }
        break :blk list;
    };

    fn storage(comptime kind: Record) struct { field: []const u8, limit: usize } {
        return switch (kind) {
            .dialog_line => .{ .field = "lines", .limit = max_lines },
            .trigger => .{ .field = "triggers", .limit = max_triggers },
            .script_flag => .{ .field = "flags", .limit = max_flags },
            .script_ids => @compileError("Script ID history does not store rows"),
        };
    }
};

const IdHistory = struct {
    dialog_line: Id = 0,
    trigger: Id = 0,
    script_flag: Id = 0,

    fn merge(history: *IdHistory, other: IdHistory) void {
        inline for (comptime std.meta.fieldNames(IdHistory)) |field| {
            @field(history, field) = @max(@field(history, field), @field(other, field));
        }
    }
};

pub const Script = struct {
    lines: std.ArrayListUnmanaged(Line) = .{},
    triggers: std.ArrayListUnmanaged(Trigger) = .{},
    flags: std.ArrayListUnmanaged(Flag) = .{},
    id_history: IdHistory = .{},

    pub fn deinit(s: *Script) void {
        inline for (Record.row_kinds) |kind| @field(s, kind.storage().field).deinit(allocator);
        s.* = .{};
    }

    pub fn clone(s: *const Script) !Script {
        var out = Script{ .id_history = s.id_history };
        errdefer out.deinit();
        inline for (Record.row_kinds) |kind| {
            const field = comptime kind.storage().field;
            @field(out, field) = try @field(s, field).clone(allocator);
        }
        return out;
    }

    pub fn sameRecords(a: *const Script, b: *const Script) bool {
        inline for (Record.row_kinds) |kind| {
            const field = comptime kind.storage().field;
            if (!sameRows(@field(a, field).items, @field(b, field).items)) return false;
        }
        return true;
    }

    fn sameRows(a: anytype, b: @TypeOf(a)) bool {
        if (std.meta.Elem(@TypeOf(a)) == u8) return std.mem.eql(u8, a, b);
        if (a.len != b.len) return false;
        for (a, b) |*left, *right| if (!sameValue(left, right)) return false;
        return true;
    }

    fn sameValue(a: anytype, b: @TypeOf(a)) bool {
        const T = @TypeOf(a.*);
        if (@typeInfo(T) != .@"struct") return std.meta.eql(a.*, b.*);
        if (@hasDecl(T, "sameScriptList")) return a.sameScriptList(b);
        inline for (std.meta.fields(T)) |field| {
            if (!sameValue(&@field(a.*, field.name), &@field(b.*, field.name))) return false;
        }
        return true;
    }

    pub fn mergeIdHistory(s: *Script, other: *const Script) void {
        s.id_history.merge(other.id_history);
    }

    pub fn index(records: anytype, id: Id) ?usize {
        if (id == 0) return null;
        for (records, 0..) |*record, i| if (record.id == id) return i;
        return null;
    }

    pub fn find(records: anytype, id: Id) ?@TypeOf(&records[0]) {
        return &records[index(records, id) orelse return null];
    }

    pub fn line(s: *const Script, id: Id) ?*const Line {
        return find(s.lines.items, id);
    }

    fn highestId(records: anytype) Id {
        var last: Id = 0;
        for (records) |*record| last = @max(last, record.id);
        return last;
    }

    pub fn full(s: *const Script, comptime kind: Record) bool {
        const spec = comptime kind.storage();
        return @field(s, spec.field).items.len >= spec.limit;
    }

    pub fn addLine(s: *Script, dialog: Id) !Id {
        return s.issue(.dialog_line, Line{ .dialog = dialog });
    }

    pub fn addTrigger(s: *Script) !Id {
        return s.issue(.trigger, Trigger{});
    }

    pub fn addFlag(s: *Script) !Id {
        return s.issue(.script_flag, Flag{});
    }

    fn issue(s: *Script, comptime kind: Record, record: anytype) !Id {
        const spec = comptime kind.storage();
        const records = &@field(s, spec.field);
        const last = &@field(s.id_history, @tagName(kind));
        var next = record;
        next.id = std.math.add(Id, @max(last.*, highestId(records.items)), 1) catch return error.ScriptLimit;
        try append(records, spec.limit, next);
        last.* = next.id;
        return next.id;
    }

    fn append(records: anytype, limit: usize, record: anytype) !void {
        if (records.items.len >= limit) return error.ScriptLimit;
        if (record.id == 0 or index(records.items, record.id) != null) return error.InvalidScript;
        try records.append(allocator, record);
    }

    pub fn parse(s: *Script, record: Record, raw: []const u8) !void {
        switch (record) {
            .script_ids => {
                const parsed = try parseJson(IdHistory, raw);
                defer parsed.deinit();
                s.id_history.merge(parsed.value);
            },
            inline else => |kind| try s.parseRecord(kind, raw),
        }
    }

    fn parseJson(comptime T: type, raw: []const u8) !std.json.Parsed(T) {
        return std.json.parseFromSlice(T, allocator, raw, .{}) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return error.InvalidScript,
        };
    }

    fn parseRecord(s: *Script, comptime kind: Record, raw: []const u8) !void {
        const spec = comptime kind.storage();
        const rows = &@field(s, spec.field);
        const parsed = try parseJson(@TypeOf(rows.items[0]), raw);
        defer parsed.deinit();
        try append(rows, spec.limit, parsed.value);
        const last = &@field(s.id_history, @tagName(kind));
        last.* = @max(last.*, parsed.value.id);
    }

    pub fn write(s: *const Script, out: anytype) !void {
        var history = s.id_history;
        inline for (Record.row_kinds) |kind| {
            const spec = comptime kind.storage();
            const rows = @field(s, spec.field).items;
            try writeRecords(kind, rows, out);
            const last = &@field(history, @tagName(kind));
            if (last.* <= highestId(rows)) last.* = 0;
        }
        if (!std.meta.eql(history, IdHistory{})) try writeRecords(.script_ids, &[_]IdHistory{history}, out);
    }

    fn writeRecords(comptime record: Record, rows: anytype, out: anytype) !void {
        for (rows) |*row| try map_records.writeRecord(record, row.*, out);
    }

    pub fn removeLine(s: *Script, id: Id) void {
        const at = index(s.lines.items, id) orelse return;
        const whole = s.lines.items[at].opens();
        var i = s.lines.items.len;
        while (i > 0) {
            i -= 1;
            const row = &s.lines.items[i];
            if (row.id == id or (whole and row.dialog == id)) {
                s.clearTarget(.line, row.id);
                _ = s.lines.orderedRemove(i);
                continue;
            }
            if (row.next == id) row.next = 0;
            for (row.choices.values.slice()) |*choice| if (choice.next == id) {
                choice.next = 0;
            };
        }
        if (whole) s.clearTarget(.dialog, id);
    }

    pub fn removeFlag(s: *Script, id: Id) void {
        _ = s.flags.orderedRemove(index(s.flags.items, id) orelse return);
        s.clearTarget(.flag, id);
    }

    fn clearTarget(s: *Script, kind: TargetKind, id: Id) void {
        for (s.lines.items) |*row| for (row.choices.values.slice()) |*choice| {
            if (kind == .flag and choice.set_flag == id) choice.set_flag = 0;
            clearConditions(&choice.conditions, kind, id);
        };
        for (s.triggers.items) |*rule| {
            if (kind == .line and rule.line == id) rule.line = null;
            for (rule.actions.values.slice()) |*a| if (a.kind.targetKind() == kind and a.target == id) {
                a.target = 0;
            };
            clearConditions(&rule.conditions, kind, id);
        }
    }

    fn clearConditions(conditions: *Conditions, kind: TargetKind, id: Id) void {
        for (conditions.values.slice()) |*c| if (c.kind.targetKind() == kind and c.target == id) {
            c.target = 0;
        };
    }

    fn validateConditions(s: *const Script, conditions: *const Conditions) !void {
        for (conditions.items()) |c| {
            if (!s.validTarget(c.kind.targetKind(), c.target)) return error.InvalidScript;
        }
    }

    pub fn validate(s: *const Script) !void {
        for (s.lines.items) |*row| {
            if (row.dialog != 0 and !s.isDialog(row.dialog)) return error.InvalidScript;
            if (!s.canGo(row.root(), row.next)) return error.InvalidScript;
            for (row.choices.items()) |*choice| {
                if (!s.canGo(row.root(), choice.next) or !s.validTarget(.flag, choice.set_flag)) return error.InvalidScript;
                try s.validateConditions(&choice.conditions);
            }
        }
        for (s.triggers.items) |*rule| {
            if (rule.line) |id| if (s.line(id) == null) return error.InvalidScript;
            try s.validateConditions(&rule.conditions);
            for (rule.actions.items()) |a| {
                if (!s.validTarget(a.kind.targetKind(), a.target)) return error.InvalidScript;
            }
        }
    }

    fn validTarget(s: *const Script, kind: TargetKind, id: Id) bool {
        if (id == 0) return true;
        return switch (kind) {
            .dialog => s.isDialog(id),
            .line => s.line(id) != null,
            .flag => index(s.flags.items, id) != null,
            .none => false,
        };
    }

    pub fn isDialog(s: *const Script, id: Id) bool {
        return (s.line(id) orelse return false).opens();
    }

    fn canGo(s: *const Script, dialog: Id, id: Id) bool {
        if (id == 0) return true;
        return (s.line(id) orelse return false).root() == dialog;
    }
};

pub fn label(value: []const u8) Label {
    return Label.fromSlice(std.mem.trim(u8, value, " ")) catch unreachable;
}
