const text_format = @import("text_format.zig");
const item_facts = @import("item_facts.zig");
const map_items = @import("map_items.zig");
const map_placement = @import("placement.zig");
const foe_model = @import("foe.zig");
const tips = @import("editor_tip.zig");
const hud = @import("hud.zig");
const Item = map_items.Item;
const Loot = map_items.Loot;
const notes = @import("notes.zig");
const Message = tips.Message;
const Placement = map_placement.Placement;

const chest_title = "Chest";
const pickup_title = "Pickup";
const item_row = text_format.Format("\n{s}   {d}", .{ text_format.longest(Item, Item.name), u8 });
const note_row = text_format.Format("\nNote   {s}", .{notes.max_title});

const more_row = text_format.Format("\n{d} more", .{usize});
const item_rows = @min(Loot.items.len, tips.max_rows - 2);

comptime {
    if (@max(chest_title.len, pickup_title.len) + item_rows * item_row.max + more_row.max + note_row.max > (Message{}).capacity()) @compileError("a full chest needs a longer tooltip");
}

pub fn itemText(item: Item, elsewhere: usize) Message {
    var out = Message{};
    out.appendSliceAssumeCapacity(item.name());
    for (item_facts.lines(item)) |line| {
        out.appendAssumeCapacity('\n');
        out.appendSliceAssumeCapacity(line);
    }
    if (elsewhere != 0) out.writer().print("\nOther placements   {d}", .{elsewhere}) catch unreachable;
    return out;
}

pub fn noteText(note: ?notes.Note) Message {
    var out = Message{};
    const held = note orelse {
        out.appendSliceAssumeCapacity("Note\nGive it any title and text.\nThe player reads it from Items in the Tome.");
        return out;
    };
    out.appendSliceAssumeCapacity(held.title());
    if (held.body().len == 0) return out;
    const excerpt = text_format.clip(held.body(), 240);
    out.writer().print("\n{s}{s}", .{ excerpt, if (excerpt.len < held.body().len) hud.fit_suffix else "" }) catch unreachable;
    return out;
}

fn contents(title: []const u8, loot: Loot) Message {
    return detailed(title, loot) orelse listed(title, loot, false) catch unreachable;
}

fn detailed(title: []const u8, loot: Loot) ?Message {
    var rows: usize = 1 + @as(usize, @intFromBool(loot.note != null));
    for (Loot.items) |item| if (loot.count(item) != 0) {
        rows += 1 + item_facts.lines(item).len;
    };
    if (rows > tips.max_rows) return null;
    return listed(title, loot, true) catch null;
}

fn listed(title: []const u8, loot: Loot, stats: bool) !Message {
    var out = Message{};
    try out.appendSlice(title);
    var kinds: usize = 0;
    for (Loot.items) |item| kinds += @intFromBool(loot.count(item) != 0);
    const named = if (kinds > item_rows) item_rows - 1 else kinds;
    var shown: usize = 0;
    for (Loot.items) |item| {
        const count = loot.count(item);
        if (count == 0) continue;
        if (shown == named) break;
        shown += 1;
        var row: item_row.Buffer = undefined;
        try out.appendSlice(item_row.print(&row, .{ item.name(), count }));
        if (stats) for (item_facts.lines(item)) |line| {
            try out.appendSlice("\n    ");
            try out.appendSlice(line);
        };
    }
    if (shown < kinds) {
        var row: more_row.Buffer = undefined;
        try out.appendSlice(more_row.print(&row, .{kinds - shown}));
    }
    if (loot.note) |note| {
        var row: note_row.Buffer = undefined;
        try out.appendSlice(note_row.print(&row, .{note.title()}));
    }
    return out;
}

pub fn kindText(kind: map_placement.Kind) ?Message {
    if (kind == .cracked_fragment) return itemText(.cracked_fragment, 0);
    const spawn = kind.spawnKind() orelse return null;
    const tuning = foe_model.tuning(spawn);
    var out = Message{};
    out.writer().print("{d} HP, {d} Fragments", .{ tuning.hp, tuning.fragments }) catch unreachable;
    return out;
}

pub fn placementName(p: *const Placement) [:0]const u8 {
    return @import("editor_commands.zig").kindLabel(p.kind);
}

pub fn placementText(p: *const Placement) ?Message {
    if (p.kind.holdsItem()) return contents(if (p.kind == .chest) chest_title else pickup_title, p.loot);
    const kind = p.kind.spawnKind() orelse return null;
    var out = Message{};
    out.writer().print("{s}   {s}\nAI   {s}\nSpawn time   {s}", .{
        placementName(p),
        kindText(p.kind).?.constSlice(),
        if (kind == .mimic) "Waits for opening" else p.foeAI().label(),
        p.spawnTime().label(),
    }) catch unreachable;
    return out;
}
