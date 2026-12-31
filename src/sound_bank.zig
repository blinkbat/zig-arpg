const std = @import("std");
const mix = @import("sound_mix.zig");
const io = @import("sound_io.zig");
const store = @import("world_store.zig");
const script = @import("map_script.zig");
const text_format = @import("text_format.zig");
const Kind = @import("foe_kind.zig").Kind;
const retired_brawler = @import("retired_brawler.zig");
const a = mix.alloc;
const Name = mix.Name;

pub const Group = enum { hero, combat, crystal, world, loot, foes, bosses, voices };
pub const Cue = enum {
    footstep,
    splash,
    roll,
    drink,
    hurt,
    death,
    revive,
    last_stand,
    swing,
    heavy_swing,
    bow_shot,
    firebolt,
    parry_attempt,
    parry,
    block,
    guard_break,
    hook_fire,
    hook_catch,
    hook_glance,
    hook_land,
    sit_at_crystal,
    leave_crystal,
    learn_passive,
    refund_passive,
    memorize_spell,
    enter_cave,
    open_gate,
    cross_fog,
    climb_ladder,
    drop_ladder,
    cut_vines,
    inspect,
    boulder_impact,
    keg_explosion,
    spore_explosion,
    break_bones,
    break_wood,
    break_goods,
    open_chest,
    take_chest_loot,
    pickup,
    reclaim_bud,
    pub fn group(c: Cue) Group {
        return switch (c) {
            .footstep, .splash, .roll, .drink, .hurt, .death, .revive, .last_stand => .hero,
            .swing, .heavy_swing, .bow_shot, .firebolt, .parry_attempt, .parry, .block, .guard_break, .hook_fire, .hook_catch, .hook_glance, .hook_land => .combat,
            .sit_at_crystal, .leave_crystal, .learn_passive, .refund_passive, .memorize_spell => .crystal,
            .open_chest, .take_chest_loot, .pickup, .reclaim_bud => .loot,
            .enter_cave, .open_gate, .cross_fog, .climb_ladder, .drop_ladder, .cut_vines, .inspect, .boulder_impact, .keg_explosion, .spore_explosion, .break_bones, .break_wood, .break_goods => .world,
        };
    }
};
pub const Action = enum { attack, hurt, death };
pub const Key = script.List(u8, 96);
const line_prefix = "line/";
const FoeKey = text_format.Format("{s}/{s}", .{ text_format.longestTag(Kind), text_format.longestTag(Action) });
const LineKey = text_format.Format(line_prefix ++ "{s}/{d}", .{ @import("map_names.zig").name_capacity, script.Id });
const LineLabel = text_format.Format("#{d}  {s}  {s}", .{ script.Id, script.Label.max, script.Prose.max });

comptime {
    if (@max(FoeKey.max, LineKey.max, text_format.longestTag(Cue)) > Key.max) @compileError("Sound event key exceeds bank capacity");
}

const EventContext = struct {
    pub fn hash(_: EventContext, key: []const u8) u64 {
        var buf: [Key.max]u8 = undefined;
        if (@import("builtin").os.tag == .windows and key.len <= buf.len and std.mem.startsWith(u8, key, line_prefix))
            return std.hash_map.hashString(std.ascii.lowerString(&buf, key));
        return std.hash_map.hashString(key);
    }

    pub fn eql(_: EventContext, left: []const u8, right: []const u8) bool {
        return sameEvent(left, right);
    }
};

fn sameEvent(left: []const u8, right: []const u8) bool {
    if (left.len != right.len) return false;
    if (left.len <= Key.max and std.mem.startsWith(u8, left, line_prefix) and std.mem.startsWith(u8, right, line_prefix))
        return @import("map_files.zig").sameName(left, right);
    return std.mem.eql(u8, left, right);
}

pub fn foeKey(kind: Kind, action: Action) Key {
    var buf: FoeKey.Buffer = undefined;
    return Key.fromSlice(FoeKey.print(&buf, .{ @tagName(kind), @tagName(action) })) catch unreachable;
}
pub fn lineKey(map: []const u8, id: script.Id) Key {
    var buf: LineKey.Buffer = undefined;
    return Key.fromSlice(LineKey.print(&buf, .{ map, id })) catch unreachable;
}
pub fn foeGroup(kind: Kind) Group {
    return if (kind == .twinned_centipede or @import("foe.zig").tuning(kind).boss) .bosses else .foes;
}
pub const Event = struct { key: Key, group: Group, label: Key };
pub const Catalog = std.BoundedArray(Event, std.enums.values(Cue).len + std.enums.values(Kind).len * std.enums.values(Action).len + script.max_lines);
pub fn catalog(map: []const u8, lines: []const script.Line) Catalog {
    var list = Catalog{};
    for (std.enums.values(Cue)) |cue| {
        const key = Key.fromSlice(@tagName(cue)) catch unreachable;
        list.appendAssumeCapacity(.{ .key = key, .group = cue.group(), .label = pretty(key, false) });
    }
    for ([_]Group{ .foes, .bosses }) |group| for (std.enums.values(Kind)) |kind| {
        if (foeGroup(kind) != group) continue;
        for (std.enums.values(Action)) |act| {
            const key = foeKey(kind, act);
            list.appendAssumeCapacity(.{ .key = key, .group = group, .label = pretty(key, true) });
        }
    };
    if (map.len != 0) for (lines) |*line| {
        var buf: LineLabel.Buffer = undefined;
        const words = LineLabel.print(&buf, .{ line.id, if (line.name.items().len != 0) line.name.items() else line.speaker.items(), line.text.items() });
        var label = Key.fromSlice(text_format.clip(words, Key.max)) catch unreachable;
        std.mem.replaceScalar(u8, label.values.slice(), '\n', ' ');
        list.appendAssumeCapacity(.{ .key = lineKey(map, line.id), .group = .voices, .label = label });
    };
    return list;
}
fn pretty(key: Key, title: bool) Key {
    var name = key;
    var upper = true;
    for (name.values.slice()) |*c| {
        if (c.* == '_' or c.* == '/') {
            upper = title and c.* == '_';
            c.* = ' ';
        } else if (upper) {
            c.* = std.ascii.toUpper(c.*);
            upper = false;
        }
    }
    return name;
}
const file = "sounds.bank";
pub const checkout_path = @import("looks_store.zig").asset_dir ++ "/" ++ file;
const magic = "WANDER1\n";
const max_bytes = 256 * 1024 * 1024;
const Entry = struct {
    id: u64,
    name: Name,
    keys: []const Key,
    data: mix.Samples,
    fn deinit(e: Entry) void {
        a.free(e.keys);
        a.free(e.data);
    }
    pub fn has(e: Entry, key: []const u8) bool {
        for (e.keys) |*k| if (sameEvent(k.items(), key)) return true;
        return false;
    }
};
var live: ?*Bank = null;
pub fn emit(cue: Cue) void {
    if (live) |bank| bank.trigger(@tagName(cue), 1, false);
}
const full_volume_range = 6;
const silent_range = 20;

pub fn foe(kind: Kind, act: Action, pos: anytype) void {
    const bank = live orelse return;
    const distance = std.math.hypot(pos.x - bank.x, pos.z - bank.z);
    const gain = std.math.clamp((silent_range - distance) / (silent_range - full_volume_range), 0, 1);
    if (gain > 0) bank.trigger(foeKey(kind, act).items(), gain, false);
}

const Variations = struct {
    indices: std.ArrayListUnmanaged(usize) = .{},
    turn: ?usize = null,
};

const Index = struct {
    ids: std.AutoHashMapUnmanaged(u64, usize) = .{},
    events: std.HashMapUnmanaged([]const u8, Variations, EventContext, std.hash_map.default_max_load_percentage) = .{},

    fn deinit(index: *Index) void {
        var it = index.events.valueIterator();
        while (it.next()) |group| group.indices.deinit(std.heap.smp_allocator);
        index.events.deinit(a);
        index.ids.deinit(a);
    }

    fn add(index: *Index, entry: Entry, i: usize) !void {
        const id = try index.ids.getOrPut(a, entry.id);
        if (id.found_existing) return error.BadBank;
        id.value_ptr.* = i;
        for (entry.keys) |*key| {
            const group = try index.events.getOrPut(a, key.items());
            if (!group.found_existing) group.value_ptr.* = .{};
            const indices = &group.value_ptr.indices;
            if (indices.getLastOrNull() != i) try indices.append(std.heap.smp_allocator, i);
        }
    }
};

pub const Bank = struct {
    root: ?std.fs.Dir = null,
    entries: std.ArrayListUnmanaged(Entry) = .{},
    index: Index = .{},
    speech: Key = .{},
    speech_serial: u32 = 0,
    x: f32 = 0,
    z: f32 = 0,
    blocked: bool = false,
    listening: bool = false,

    pub fn init(bank: *Bank, root: ?std.fs.Dir) void {
        bank.root = root;
        bank.read() catch |err| {
            std.log.warn("Cannot load sounds ({s})", .{@errorName(err)});
            bank.deinit();
            bank.* = .{ .root = root, .blocked = true };
        };
        live = bank;
    }
    pub fn deinit(bank: *Bank) void {
        if (live == bank) {
            live = null;
            io.shutdown();
        }
        bank.index.deinit();
        for (bank.entries.items) |e| e.deinit();
        bank.entries.deinit(a);
        bank.* = .{};
    }
    pub fn listen(bank: *Bank, g: anytype, map: []const u8) void {
        bank.listening = true;
        bank.x = g.pos.x;
        bank.z = g.pos.z;
        if (!g.script.active or g.script.shown == 0) return bank.endLine();
        const key = lineKey(map, g.script.shown);
        if (bank.speech_serial == g.script.line_serial and sameEvent(key.items(), bank.speech.items())) return;
        bank.endLine();
        bank.speech = key;
        bank.speech_serial = g.script.line_serial;
        bank.trigger(key.items(), 1, true);
    }
    pub fn leavePlay(bank: *Bank) void {
        if (!bank.listening) return;
        bank.listening = false;
        bank.speech = .{};
        io.stop();
    }
    fn endLine(bank: *Bank) void {
        if (bank.speech.items().len != 0) io.silenceSpeech();
        bank.speech = .{};
    }
    fn trigger(bank: *Bank, key: []const u8, gain: f32, speech: bool) void {
        const e = bank.next(key) orelse return;
        io.play(e.data, gain, speech);
    }
    pub fn next(bank: *Bank, key: []const u8) ?Entry {
        const group = bank.index.events.getPtr(key) orelse return null;
        const indices = group.indices.items;
        const turn = group.turn orelse 0;
        group.turn = (turn + 1) % indices.len;
        return bank.entries.items[indices[turn]];
    }
    pub fn variations(bank: *const Bank, key: []const u8) []const usize {
        const group = bank.index.events.getPtr(key) orelse return &.{};
        return group.indices.items;
    }
    pub fn find(bank: *const Bank, id: u64) ?Entry {
        return bank.entries.items[bank.index.ids.get(id) orelse return null];
    }
    pub fn assigned(bank: *const Bank, id: u64, key: []const u8) bool {
        return if (bank.find(id)) |e| e.has(key) else false;
    }
    fn read(bank: *Bank) !void {
        const data = @import("looks_store.zig").readAsset(a, bank.root, file, max_bytes) catch |err| switch (err) {
            error.FileNotFound => return bank.parse(@embedFile("assets/" ++ file)),
            else => return err,
        };
        defer a.free(data);
        try bank.parse(data);
    }
    fn parse(bank: *Bank, data: []const u8) !void {
        if (!std.mem.startsWith(u8, data, magic)) return error.BadBank;
        var stream = std.io.fixedBufferStream(data);
        stream.pos = magic.len;
        const r = stream.reader();
        while (stream.pos < data.len) {
            const id = try r.readInt(u64, .little);
            if (id == 0 or bank.index.ids.contains(id)) return error.BadBank;
            const name = try readName(Name, r);
            const n = try r.readInt(u16, .little);
            if (n == 0) return error.BadBank;
            const keys = try a.alloc(Key, n);
            errdefer a.free(keys);
            for (keys) |*k| {
                k.* = try readName(Key, r);
                inline for (comptime std.enums.values(Action)) |action| {
                    if (std.mem.eql(u8, k.items(), retired_brawler.morel_tag ++ "/" ++ @tagName(action))) k.* = foeKey(.split_morel, action);
                }
            }
            const frames = try r.readInt(u32, .little);
            if (frames == 0 or frames > mix.limit or frames * 2 > data.len - stream.pos) return error.BadBank;
            const samples = try a.alloc(f32, frames);
            errdefer a.free(samples);
            for (samples) |*v| v.* = mix.readPcm(try r.readInt(i16, .little));
            const entry = Entry{ .id = id, .name = name, .keys = keys, .data = samples };
            try bank.entries.ensureUnusedCapacity(a, 1);
            try bank.index.add(entry, bank.entries.items.len);
            bank.entries.appendAssumeCapacity(entry);
        }
    }
    fn readName(comptime T: type, r: anytype) !T {
        var buf: [T.max]u8 = undefined;
        const n = try r.readByte();
        if (n == 0 or n > buf.len) return error.BadBank;
        try r.readNoEof(buf[0..n]);
        if (!std.unicode.utf8ValidateSlice(buf[0..n]) or std.mem.indexOfScalar(u8, buf[0..n], 0) != null) return error.BadBank;
        return T.fromSlice(buf[0..n]);
    }
    fn write(entries: []const Entry, w: anytype) !void {
        try w.writeAll(magic);
        for (entries) |e| {
            try w.writeInt(u64, e.id, .little);
            try w.writeByte(@intCast(e.name.items().len));
            try w.writeAll(e.name.items());
            try w.writeInt(u16, @intCast(e.keys.len), .little);
            for (e.keys) |*key| {
                try w.writeByte(@intCast(key.items().len));
                try w.writeAll(key.items());
            }
            try w.writeInt(u32, @intCast(e.data.len), .little);
            try mix.writePcm(e.data, w);
        }
    }
    pub fn change(bank: *Bank, id: u64, name: Name, samples: mix.Samples, toggle: ?Key) !void {
        if (bank.blocked) return error.UnreadableBank;
        const old = bank.find(id);
        if (old == null and toggle == null) return;
        var keys = std.ArrayList(Key).init(a);
        defer keys.deinit();
        if (samples.len != 0) {
            if (old) |e| for (e.keys) |key| {
                if (toggle == null or !sameEvent(toggle.?.items(), key.items())) try keys.append(key);
            };
            if (toggle) |key| if (!bank.assigned(id, key.items())) {
                try keys.append(key);
            };
        }
        if (keys.items.len > std.math.maxInt(u16)) return error.TooManyLinks;
        const fresh = Entry{ .id = id, .name = name, .keys = try keys.toOwnedSlice(), .data = undefined };
        errdefer a.free(fresh.keys);
        const pcm = try a.alloc(f32, if (fresh.keys.len > 0) samples.len else 0);
        errdefer a.free(pcm);
        for (pcm, 0..) |*v, i| v.* = mix.quantize(samples[i]);
        var replacement = fresh;
        replacement.data = pcm;
        var entries: std.ArrayListUnmanaged(Entry) = .{};
        errdefer entries.deinit(a);
        for (bank.entries.items) |e| {
            if (e.id != id) try entries.append(a, e) else if (pcm.len != 0) try entries.append(a, replacement);
        }
        if (old == null and pcm.len != 0) try entries.append(a, replacement);
        var index = Index{};
        errdefer index.deinit();
        for (entries.items, 0..) |entry, i| try index.add(entry, i);
        var dir = try store.storeDir(bank.root, @import("looks_store.zig").asset_dir, true);
        defer dir.close();
        try store.publishFile(dir, file, entries.items, write, max_bytes, .replace);
        if (live == bank) io.stop();
        bank.index.deinit();
        if (old) |e| e.deinit();
        bank.entries.deinit(a);
        bank.entries = entries;
        bank.index = index;
    }
};

test "assigned sounds rotate independently and unassignment removes unused audio from the build" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const key = foeKey(.pib, .attack);
    const name = try Name.fromSlice("test_pib");
    try bank.change(1, name, &.{ -2, 0.2, 2 }, key);
    try bank.change(2, name, &.{0.4}, key);
    try bank.change(2, name, &.{0.4}, foeKey(.pib, .hurt));
    var other = Bank{ .root = tmp.dir };
    defer other.deinit();
    try other.read();
    try std.testing.expectEqualSlices(f32, other.find(1).?.data, bank.find(1).?.data);
    try std.testing.expectEqual(@as(u64, 1), other.next(key.items()).?.id);
    try std.testing.expectEqual(@as(u64, 2), other.next(key.items()).?.id);
    try std.testing.expectEqual(@as(u64, 1), other.next(key.items()).?.id);
    try other.change(1, name, &.{0.2}, key);
    try std.testing.expect(other.find(1) == null and other.find(2).?.keys.len == 2);
    try std.testing.expectEqualSlices(usize, &.{0}, other.variations(key.items()));
    try std.testing.expectEqual(@as(u64, 2), other.next(key.items()).?.id);
}

test "returning to the same dialogue line plays the next voice once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const map = "test_dialogue";
    const key = lineKey(map, 1);
    const name = try Name.fromSlice("test_voice");
    try bank.change(1, name, &.{0.2}, key);
    try bank.change(2, name, &.{0.4}, key);
    var w = try @import("map_format.zig").parse(
        \\version: 9
        \\dialog_line: {"id":1,"choices":[{"text":"Repeat","next":1}]}
    );
    defer w.deinit();
    var g = @import("game.zig").Game{};
    defer g.deinit();
    g.script.open(1);
    bank.listen(&g, map);
    bank.listen(&g, map);
    try std.testing.expectEqual(@as(?usize, 1), bank.index.events.get(key.items()).?.turn);
    g.script.choose(&w.script, 0);
    bank.listen(&g, map);
    try std.testing.expectEqual(@as(?usize, 0), bank.index.events.get(key.items()).?.turn);
}

test "voices follow map filename matching without changing saved spelling" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const name = try Name.fromSlice("test_voice");
    const original = lineKey("test_Cave", 42);
    const link = lineKey("test_cave", 42);
    try bank.change(1, name, &.{0.2}, original);
    var loaded = Bank{ .root = tmp.dir };
    defer loaded.deinit();
    try loaded.read();
    try std.testing.expectEqualStrings(original.items(), loaded.find(1).?.keys[0].items());
    const same = @import("map_files.zig").sameName("test_Cave", "test_cave");
    try std.testing.expectEqual(same, loaded.assigned(1, link.items()));
    try std.testing.expectEqual(same, loaded.next(link.items()) != null);
    try std.testing.expectEqual(same, loaded.variations(link.items()).len == 1);
    try loaded.change(1, name, &.{0.2}, link);
    try std.testing.expectEqual(same, loaded.find(1) == null);
}

test "a failed bank publication preserves the variations and next turn" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const key = try Key.fromSlice("footstep");
    const name = try Name.fromSlice("step");
    try bank.change(1, name, &.{0.2}, key);
    try bank.change(2, name, &.{0.4}, key);
    const original = bank.find(2).?.data[0];
    try std.testing.expectEqual(@as(u64, 1), bank.next(key.items()).?.id);
    try tmp.dir.deleteFile(checkout_path);
    try tmp.dir.makeDir(checkout_path);
    if (bank.change(2, name, &.{0.3}, key)) |_| return error.UnexpectedPublication else |_| {}
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, bank.variations(key.items()));
    try std.testing.expectEqual(@as(u64, 2), bank.next(key.items()).?.id);
    try std.testing.expectEqual(original, bank.find(2).?.data[0]);
}

test "sound events follow a Pib winding up and losing health and the hero sitting at a crystal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const name = try Name.fromSlice("test_hit");
    for ([_][]const u8{ "pib/attack", "pib/hurt", "sit_at_crystal" }) |key| try bank.change(1, name, &.{0.1}, try Key.fromSlice(key));
    live = &bank;
    var map = @import("world.zig").World{};
    defer map.deinit();
    const fixture = @import("game_fixture.zig");
    try fixture.crystalTestWorld(&map);
    const area = try fixture.loadedArena(&map);
    defer area.destroy();
    var game = @import("game.zig").Game.fresh(area);
    defer game.deinit();
    var pib = @import("foe.zig").Foe.spawn(.pib, game.pos);
    pib.windUp(0);
    pib.wound(1);
    try std.testing.expect(bank.index.events.get("pib/attack").?.turn != null);
    try std.testing.expect(bank.index.events.get("pib/hurt").?.turn != null);
    try std.testing.expect(bank.index.events.get("sit_at_crystal").?.turn == null);
    @import("game_rest.zig").sit(&game, 0, area);
    try std.testing.expect(bank.index.events.get("sit_at_crystal").?.turn != null);
}

test "one revive variation plays per death even when returning to another map" {
    const fixture = @import("game_fixture.zig");
    const maps = @import("map_bundle.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const key = try Key.fromSlice("revive");
    try bank.change(1, try Name.fromSlice("first"), &.{0.1}, key);
    try bank.change(2, try Name.fromSlice("second"), &.{0.2}, key);
    live = &bank;
    var root = try maps.loadBundled(maps.cave_fixture);
    defer root.deinit();
    const area = try fixture.loadedArena(&root);
    defer area.destroy();
    var game = @import("driver.zig").freshGame(0, area);
    defer game.deinit();
    var travel = @import("cave_travel.zig").Travel{};
    defer travel.deinit();
    travel.rememberCrystal();
    const door = try fixture.caveIndex(&game, try fixture.doorOf(&root, .cave));
    fixture.crossCave(&travel, &game, door, 0, &root, maps.cave_fixture, .{ .root = tmp.dir }, area);
    try std.testing.expect(travel.current != null);
    for ([_]usize{ 1, 0 }) |turn| {
        game.traveler.hp = 0;
        game.state = .dead;
        travel.rise(&game, 0, &root, null, area);
        try std.testing.expect(travel.current == null and game.state == .playing);
        try std.testing.expectEqual(@as(?usize, turn), bank.index.events.get("revive").?.turn);
    }
}

test "a damaging charge sounds at crouch and a dash into a punch sounds at punch windup" {
    const fixture = @import("game_fixture.zig");
    const ai = @import("foe_ai.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const area = try fixture.loadedArena(&.{});
    defer area.destroy();
    live = &bank;
    for ([_]Kind{ .pib, .golem }) |kind| {
        const key = foeKey(kind, .attack);
        try bank.change(1, try Name.fromSlice("first"), &.{0.1}, key);
        try bank.change(2, try Name.fromSlice("second"), &.{0.2}, key);
        var game = fixture.loneFoe(kind, 3, area);
        defer game.deinit();
        const f = &game.foes[0];
        f.state = .chase;
        const dash = f.tune().dash.?;
        ai.groundChase(f, game.pos, game.pos, 3, area, game.luck.random(), &game.fx, game.time);
        try std.testing.expect(f.state == .crouch);
        const event = bank.index.events.getPtr(key.items()).?;
        try std.testing.expectEqual(@as(?usize, if (kind == .pib) 1 else null), event.turn);
        while (f.state == .crouch) ai.advanceCrouch(f, game.pos, dash);
        while (f.state == .dash) _ = ai.advanceDash(f, dash, game.pos, true, area, game.luck.random(), &game.fx);
        try std.testing.expect(if (kind == .pib) f.state == .recover else f.state == .windup);
        try std.testing.expectEqual(@as(?usize, 1), event.turn);
    }
}

test "sound catalogue keeps every trigger unique and voice lines specific to the map" {
    try std.testing.expectEqual(Group.bosses, foeGroup(.twinned_centipede));
    try std.testing.expectEqual(Group.bosses, foeGroup(.mother_lantern));
    try std.testing.expectEqual(Group.foes, foeGroup(.corruptor));
    const list = catalog("test_first", &.{.{ .id = 42 }});
    for (list.constSlice(), 0..) |*event, i| {
        for (list.constSlice()[0..i]) |*earlier| try std.testing.expect(!std.mem.eql(u8, earlier.key.items(), event.key.items()));
    }
    const line = list.constSlice()[list.len - 1];
    try std.testing.expectEqualStrings("line/test_first/42", line.key.items());
    try std.testing.expect(!std.mem.eql(u8, line.key.items(), lineKey("test_second", 42).items()));
}

test "sound bank refuses a truncated mix and protects unreadable files" {
    var bank = Bank{};
    defer bank.deinit();
    try std.testing.expectError(error.EndOfStream, bank.parse(magic ++ "abc"));
    bank.blocked = true;
    try std.testing.expectError(error.UnreadableBank, bank.change(1, try Name.fromSlice("test_no_overwrite"), &.{0.25}, foeKey(.pib, .hurt)));
}

test "Creeping Puffball inherits its former sound keys" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    try bank.change(1, try Name.fromSlice("screech"), &.{0.1}, try Key.fromSlice("brain_mushroom/attack"));
    var other = Bank{ .root = tmp.dir };
    defer other.deinit();
    try other.read();
    try std.testing.expect(other.assigned(1, foeKey(.split_morel, .attack).items()));
}
