const std = @import("std");
const text_format = @import("text_format.zig");
const item_facts = @import("item_facts.zig");
const map_items = @import("map_items.zig");
const map_placement = @import("placement.zig");
const foe_model = @import("foe.zig");
const tips = @import("editor_tip.zig");
const Item = map_items.Item;
const Loot = map_items.Loot;
const Message = tips.Message;
const Placement = map_placement.Placement;

const chest_title = "Chest";
const pickup_title = "Pickup";
const item_row = text_format.Format("\n{s}   {d}", .{ text_format.longest(Item, Item.name), u8 });

comptime {
    if (1 + Loot.items.len > tips.max_rows) @compileError("a full chest needs a shorter tooltip");
    if (@max(chest_title.len, pickup_title.len) + Loot.items.len * item_row.max > (Message{}).capacity()) @compileError("a full chest needs a longer tooltip");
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

fn contents(title: []const u8, loot: Loot) Message {
    return detailed(title, loot) orelse listed(title, loot, false) catch unreachable;
}

fn detailed(title: []const u8, loot: Loot) ?Message {
    var rows: usize = 1;
    for (Loot.items) |item| if (loot.count(item) != 0) {
        rows += 1 + item_facts.lines(item).len;
    };
    if (rows > tips.max_rows) return null;
    return listed(title, loot, true) catch null;
}

fn listed(title: []const u8, loot: Loot, stats: bool) !Message {
    var out = Message{};
    try out.appendSlice(title);
    for (Loot.items) |item| {
        const count = loot.count(item);
        if (count == 0) continue;
        var row: item_row.Buffer = undefined;
        try out.appendSlice(item_row.print(&row, .{ item.name(), count }));
        if (stats) for (item_facts.lines(item)) |line| {
            try out.appendSlice("\n    ");
            try out.appendSlice(line);
        };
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
    if (p.kind == .chest or p.kind == .cracked_fragment) return contents(if (p.kind == .chest) chest_title else pickup_title, p.loot);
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
