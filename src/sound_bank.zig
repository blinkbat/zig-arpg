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

pub const Group = enum { hero, combat, crystal, world, loot, menus, foes, bosses, voices };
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
    set_flasks,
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
    break_chain,
    throw_switch,
    break_goods,
    open_chest,
    take_chest_loot,
    pickup,
    reclaim_bud,
    menu_open,
    menu_close,
    menu_move,
    menu_confirm,
    menu_cancel,
    menu_tab,
    menu_adjust,
    menu_denied,
    start_game,
    open_tome,
    close_tome,
    equip_item,
    remove_item,
    use_item,
    open_note,
    close_note,
    dismiss_tip,
    next_line,
    choose_reply,
    end_conversation,
    open_shop,
    close_shop,
    pub fn group(c: Cue) Group {
        return switch (c) {
            .footstep, .splash, .roll, .drink, .hurt, .death, .revive, .last_stand => .hero,
            .swing, .heavy_swing, .bow_shot, .firebolt, .parry_attempt, .parry, .block, .guard_break, .hook_fire, .hook_catch, .hook_glance, .hook_land => .combat,
            .sit_at_crystal, .leave_crystal, .learn_passive, .refund_passive, .memorize_spell, .set_flasks => .crystal,
            .open_chest, .take_chest_loot, .pickup, .reclaim_bud => .loot,
            .menu_open, .menu_close, .menu_move, .menu_confirm, .menu_cancel, .menu_tab, .menu_adjust, .menu_denied, .start_game, .open_tome, .close_tome, .equip_item, .remove_item, .use_item, .open_note, .close_note, .dismiss_tip, .next_line, .choose_reply, .end_conversation, .open_shop, .close_shop => .menus,
            .enter_cave, .open_gate, .cross_fog, .climb_ladder, .drop_ladder, .cut_vines, .inspect, .boulder_impact, .keg_explosion, .spore_explosion, .break_bones, .break_wood, .break_chain, .throw_switch, .break_goods => .world,
        };
    }
};
pub const Action = enum { attack, hurt, death };
pub const Crowd = union(enum) { cue: Cue, foes_attack, foes_struck };
pub const burst = blk: {
    const hero_action = @import("hero_action.zig");
    const melee = @import("melee.zig");
    var longest: f32 = 0;
    for (std.enums.values(hero_action.Weapon)) |weapon| {
        longest = @max(longest, hero_action.strikeWeight(weapon, .swing).?.time * (melee.light_end - melee.light_start));
        longest = @max(longest, hero_action.strikeWeight(weapon, .heavy).?.time * (melee.heavy_end - melee.heavy_active_start));
    }
    break :blk longest;
};
pub const Key = script.List(u8, 96);
const line_prefix = "line/";
const FoeKey = text_format.Format("{s}/{s}", .{ text_format.longestTag(Kind), text_format.longestTag(Action) });
const LineKey = text_format.Format(line_prefix ++ "{s}/{d}", .{ @import("map_names.zig").name_capacity, script.Id });

comptime {
    if (@max(FoeKey.max, LineKey.max, text_format.longestTag(Cue)) > Key.max) @compileError("Sound event key exceeds bank capacity");
}

fn isLineKey(key: []const u8) bool {
    return key.len <= Key.max and std.mem.startsWith(u8, key, line_prefix);
}

const EventContext = struct {
    pub fn hash(_: EventContext, key: []const u8) u64 {
        var buf: [Key.max]u8 = undefined;
        if (@import("map_files.zig").caseInsensitive(@import("builtin").os.tag) and isLineKey(key))
            return std.hash_map.hashString(std.ascii.lowerString(&buf, key));
        return std.hash_map.hashString(key);
    }

    pub fn eql(_: EventContext, left: []const u8, right: []const u8) bool {
        return sameEvent(left, right);
    }
};

pub fn sameEvent(left: []const u8, right: []const u8) bool {
    if (left.len != right.len) return false;
    if (isLineKey(left) and isLineKey(right))
        return @import("map_files.zig").sameName(left, right);
    return std.mem.eql(u8, left, right);
}

pub fn cueKey(cue: Cue) Key {
    return Key.fromSlice(@tagName(cue)) catch unreachable;
}
pub fn foeKey(kind: Kind, action: Action) Key {
    var buf: FoeKey.Buffer = undefined;
    return Key.fromSlice(FoeKey.print(&buf, .{ @tagName(kind), @tagName(action) })) catch unreachable;
}
pub fn lineKey(map: []const u8, id: script.Id) Key {
    var buf: LineKey.Buffer = undefined;
    return Key.fromSlice(LineKey.print(&buf, .{ map, id })) catch unreachable;
}
pub fn lineOf(key: []const u8) ?struct { []const u8, []const u8 } {
    if (!std.mem.startsWith(u8, key, line_prefix)) return null;
    const rest = key[line_prefix.len..];
    const split = std.mem.lastIndexOfScalar(u8, rest, '/') orelse return null;
    return .{ rest[0..split], rest[split + 1 ..] };
}
pub fn foeGroup(kind: Kind) Group {
    return if (kind == .twinned_centipede or @import("foe.zig").tuning(kind).boss) .bosses else .foes;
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
var latest: ?Cue = null;
pub fn takeLatest() ?Cue {
    defer latest = null;
    return latest;
}
pub fn emit(cue: Cue) void {
    sound(cue, 1);
}
pub fn emitAt(cue: Cue, pos: anytype) void {
    sound(cue, if (live) |bank| bank.nearness(pos) else 1);
}
fn sound(cue: Cue, gain: f32) void {
    latest = cue;
    if (live) |bank| bank.trigger(@tagName(cue), gain, if (cue.group() == .menus) .menu else .effect, .{ .cue = cue });
}
const full_volume_range = 6;
const silent_range = 20;

pub fn foe(kind: Kind, act: Action, pos: anytype) void {
    const bank = live orelse return;
    bank.trigger(foeKey(kind, act).items(), bank.nearness(pos), .effect, switch (act) {
        .attack => .foes_attack,
        .hurt, .death => .foes_struck,
    });
}

const Variations = struct {
    indices: std.ArrayListUnmanaged(usize) = .{},
    order: std.ArrayListUnmanaged(usize) = .{},
    turn: ?usize = null,

    const allocator = std.heap.smp_allocator;

    fn add(group: *Variations, i: usize) !void {
        if (group.indices.getLastOrNull() == i) return;
        try group.indices.append(allocator, i);
        if (group.indices.items.len == 2) try group.order.append(allocator, group.indices.items[0]);
        if (group.indices.items.len > 1) try group.order.append(allocator, i);
    }

    fn next(group: *Variations, random: std.Random) usize {
        const order = group.order.items;
        if (order.len == 0) {
            group.turn = 0;
            return group.indices.items[0];
        }
        const turn = group.turn orelse 0;
        if (turn == 0) {
            const last = order[order.len - 1];
            random.shuffle(usize, order);
            if (group.turn != null and order.len > 2 and order[0] == last) {
                const other = random.intRangeLessThan(usize, 1, order.len);
                std.mem.swap(usize, &order[0], &order[other]);
            }
        }
        group.turn = (turn + 1) % order.len;
        return order[turn];
    }
};

const Index = struct {
    ids: std.AutoHashMapUnmanaged(u64, usize) = .{},
    events: std.HashMapUnmanaged([]const u8, Variations, EventContext, std.hash_map.default_max_load_percentage) = .{},

    fn deinit(index: *Index) void {
        var it = index.events.valueIterator();
        while (it.next()) |group| {
            group.indices.deinit(Variations.allocator);
            group.order.deinit(Variations.allocator);
        }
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
            try group.value_ptr.add(i);
        }
    }
};

pub const Bank = struct {
    root: ?std.fs.Dir = null,
    entries: std.ArrayListUnmanaged(Entry) = .{},
    index: Index = .{},
    assignment_serial: u64 = 0,
    shuffle: std.Random.DefaultPrng = .init(0),
    speech: Key = .{},
    speech_serial: u32 = 0,
    x: f32 = 0,
    z: f32 = 0,
    blocked: bool = false,
    listening: bool = false,

    pub fn init(bank: *Bank, root: ?std.fs.Dir) void {
        bank.root = root;
        bank.shuffle = .init(std.crypto.random.int(u64));
        bank.read() catch |err| {
            std.log.warn("Cannot load sounds ({s})", .{@errorName(err)});
            bank.deinit();
            bank.* = .{ .root = root, .blocked = true };
        };
        live = bank;
        if (bank.entries.items.len != 0) io.warm();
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
        bank.trigger(key.items(), 1, .speech, null);
    }
    pub fn leavePlay(bank: *Bank) void {
        if (!bank.listening) return;
        bank.listening = false;
        bank.speech = .{};
        io.hush();
    }
    fn endLine(bank: *Bank) void {
        if (bank.speech.items().len != 0) io.silenceSpeech();
        bank.speech = .{};
    }
    fn nearness(bank: *const Bank, pos: anytype) f32 {
        const distance = std.math.hypot(pos.x - bank.x, pos.z - bank.z);
        return std.math.clamp((silent_range - distance) / (silent_range - full_volume_range), 0, 1);
    }
    fn trigger(bank: *Bank, key: []const u8, gain: f32, channel: io.Channel, crowd: ?Crowd) void {
        if (gain == 0) return;
        const e = bank.next(key) orelse return;
        io.play(e.data, gain, channel, crowd);
    }
    pub fn next(bank: *Bank, key: []const u8) ?*const Entry {
        const group = bank.index.events.getPtr(key) orelse return null;
        return &bank.entries.items[group.next(bank.shuffle.random())];
    }
    pub fn variations(bank: *const Bank, key: []const u8) []const usize {
        const group = bank.index.events.getPtr(key) orelse return &.{};
        return group.indices.items;
    }
    pub fn find(bank: *const Bank, id: u64) ?*const Entry {
        return &bank.entries.items[bank.index.ids.get(id) orelse return null];
    }
    pub fn assigned(bank: *const Bank, id: u64, key: []const u8) bool {
        return if (bank.find(id)) |e| e.has(key) else false;
    }
    fn read(bank: *Bank) !void {
        const data = @import("looks_store.zig").readAsset(a, bank.root, file, max_bytes) catch |err| switch (err) {
            error.FileNotFound => return bank.parse(@import("looks_store.zig").bundledAsset(file)),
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
            if (frames == 0 or frames > mix.limit or frames * @sizeOf(mix.Pcm) > data.len - stream.pos) return error.BadBank;
            const samples = try a.alloc(f32, frames);
            errdefer a.free(samples);
            const stored = std.mem.bytesAsSlice(mix.Pcm, data[stream.pos..][0 .. samples.len * @sizeOf(mix.Pcm)]);
            for (samples, stored) |*v, sample| v.* = mix.readPcm(std.mem.littleToNative(mix.Pcm, sample));
            stream.pos += samples.len * @sizeOf(mix.Pcm);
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
        try bank.relink(id, name, samples, toggle, .toggle);
    }
    pub fn place(bank: *Bank, id: u64, name: Name, samples: mix.Samples, key: Key, replaced: ?u64) !void {
        try bank.relink(id, name, samples, key, .{ .place = replaced });
    }
    const Linking = union(enum) { toggle, place: ?u64 };
    const Revision = struct {
        entries: std.ArrayListUnmanaged(Entry) = .{},
        fresh: std.ArrayListUnmanaged(Entry) = .{},
        retired: std.ArrayListUnmanaged(Entry) = .{},

        fn discard(r: *Revision) void {
            for (r.fresh.items) |e| e.deinit();
            r.entries.deinit(a);
        }
        fn deinit(r: *Revision) void {
            r.fresh.deinit(a);
            r.retired.deinit(a);
        }
        fn revise(r: *Revision, entry: Entry, drop: ?Key, add: ?Key) !void {
            if (entry.data.len == 0) return;
            var keys = std.ArrayList(Key).init(a);
            defer keys.deinit();
            for (entry.keys) |key| {
                if (drop == null or !sameEvent(drop.?.items(), key.items())) try keys.append(key);
            }
            if (add) |key| try keys.append(key);
            if (keys.items.len == 0) return;
            if (keys.items.len > std.math.maxInt(u16)) return error.TooManyLinks;
            try r.entries.ensureUnusedCapacity(a, 1);
            try r.fresh.ensureUnusedCapacity(a, 1);
            const pcm = try a.alloc(f32, entry.data.len);
            errdefer a.free(pcm);
            for (pcm, entry.data) |*v, sample| v.* = mix.quantize(sample);
            const revised = Entry{ .id = entry.id, .name = entry.name, .keys = try keys.toOwnedSlice(), .data = pcm };
            r.fresh.appendAssumeCapacity(revised);
            r.entries.appendAssumeCapacity(revised);
        }
    };
    fn relink(bank: *Bank, id: u64, name: Name, samples: mix.Samples, link: ?Key, linking: Linking) !void {
        if (bank.blocked) return error.UnreadableBank;
        const old = bank.find(id);
        if (old == null and link == null) return;
        const add = if (link) |key| (if (bank.assigned(id, key.items())) null else link) else null;
        var fresh: ?Entry = if (old == null) .{ .id = id, .name = name, .keys = &.{}, .data = samples } else null;
        var revision = Revision{};
        defer revision.deinit();
        errdefer revision.discard();
        for (bank.entries.items) |e| {
            const target = e.id == id;
            const replaced = linking == .place and linking.place == e.id;
            const leaves = if (target) linking == .toggle else replaced;
            const drop = if (link != null and leaves and e.has(link.?.items())) link else null;
            if (!target and drop == null) {
                try revision.entries.append(a, e);
            } else {
                try revision.retired.append(a, e);
                try revision.revise(if (target) .{ .id = id, .name = name, .keys = e.keys, .data = samples } else e, drop, if (target) add else null);
            }
            if (fresh != null and replaced) {
                try revision.revise(fresh.?, null, add);
                fresh = null;
            }
        }
        if (fresh) |entry| try revision.revise(entry, null, add);
        const entries = revision.entries;
        var index = Index{};
        errdefer index.deinit();
        for (entries.items, 0..) |entry, i| try index.add(entry, i);
        var dir = try store.storeDir(bank.root, @import("looks_store.zig").asset_dir, true);
        defer dir.close();
        try store.publishFile(dir, file, entries.items, write, max_bytes, .replace);
        if (live == bank) io.stop();
        bank.index.deinit();
        for (revision.retired.items) |e| e.deinit();
        bank.entries.deinit(a);
        bank.entries = entries;
        bank.index = index;
        bank.assignment_serial +%= 1;
    }
};

test "two sounds shuffle in pairs and unassignment removes unused audio from the build" {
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
    var starts = [_]bool{ false, false };
    for (0..32) |_| {
        const first = other.next(key.items()).?.id;
        starts[first - 1] = true;
        try std.testing.expectEqual(@as(u64, 2), other.next("pib/hurt").?.id);
        try std.testing.expect(first != other.next(key.items()).?.id);
    }
    try std.testing.expect(starts[0] and starts[1]);
    try other.change(1, name, &.{0.2}, key);
    try std.testing.expect(other.find(1) == null and other.find(2).?.keys.len == 2);
    try std.testing.expectEqualSlices(usize, &.{0}, other.variations(key.items()));
    try std.testing.expectEqual(@as(u64, 2), other.next(key.items()).?.id);
}

test "replacing a sound keeps the list order and shuffles complete cycles without adjacent repeats" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir };
    defer bank.deinit();
    const attack = foeKey(.pib, .attack);
    const hurt = foeKey(.pib, .hurt);
    const name = try Name.fromSlice("test_pib");
    try bank.change(1, name, &.{0.1}, attack);
    try bank.change(2, name, &.{0.2}, attack);
    try bank.change(2, name, &.{0.2}, hurt);
    try bank.change(4, name, &.{0.4}, attack);
    try bank.place(3, name, &.{0.3}, attack, 2);
    try bank.place(3, name, &.{0.35}, attack, 2);
    try bank.place(5, name, &.{0.5}, attack, 1);
    var loaded = Bank{ .root = tmp.dir };
    defer loaded.deinit();
    try loaded.read();
    for ([_]*Bank{ &bank, &loaded }) |b| {
        try std.testing.expect(b.find(1) == null);
        try std.testing.expectEqual(1, b.find(2).?.keys.len);
        try std.testing.expect(b.assigned(2, hurt.items()));
        var previous: ?u64 = null;
        var starts = std.StaticBitSet(6).initEmpty();
        for (0..32) |_| {
            var seen = std.StaticBitSet(6).initEmpty();
            for (0..3) |i| {
                const id = b.next(attack.items()).?.id;
                try std.testing.expect(id != previous);
                if (i == 0) starts.set(id);
                seen.set(id);
                previous = id;
            }
            try std.testing.expect(seen.isSet(5) and seen.isSet(3) and seen.isSet(4));
        }
        try std.testing.expect(starts.count() > 1);
        const list = b.variations(attack.items());
        try std.testing.expectEqual(3, list.len);
        for (list, [_]u64{ 5, 3, 4 }) |i, id| try std.testing.expectEqual(id, b.entries.items[i].id);
        try std.testing.expectEqual(mix.quantize(0.35), b.find(3).?.data[0]);
    }
}

test "a blast and a foe fade alike with distance and make no sound out of earshot" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var bank = Bank{ .root = tmp.dir, .x = 30, .z = -10 };
    defer bank.deinit();
    const blast = cueKey(.keg_explosion);
    const cry = foeKey(.pib, .death);
    for ([_]Key{ blast, cry }, 1..) |key, id| {
        try bank.change(2 * id, try Name.fromSlice("test_near"), &.{0.2}, key);
        try bank.change(2 * id + 1, try Name.fromSlice("test_near"), &.{0.2}, key);
    }
    const before = live;
    defer live = before;
    live = &bank;
    var last: f32 = 1;
    for ([_]f32{ 0, full_volume_range, 10, 15, silent_range, 2 * silent_range }) |far| {
        const at = .{ .x = bank.x, .z = bank.z - far };
        const gain = bank.nearness(at);
        if (far <= full_volume_range) try std.testing.expectEqual(1, gain) else if (far < silent_range) try std.testing.expect(gain > 0 and gain < last) else try std.testing.expectEqual(0, gain);
        last = gain;
        for ([_]Key{ blast, cry }) |key| bank.index.events.getPtr(key.items()).?.turn = null;
        emitAt(.keg_explosion, at);
        foe(.pib, .death, at);
        for ([_]Key{ blast, cry }) |key| {
            try std.testing.expectEqual(gain > 0, bank.index.events.get(key.items()).?.turn != null);
        }
    }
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
    const first = bank.next(key.items()).?.id;
    try tmp.dir.deleteFile(checkout_path);
    try tmp.dir.makeDir(checkout_path);
    if (bank.change(2, name, &.{0.3}, key)) |_| return error.UnexpectedPublication else |_| {}
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, bank.variations(key.items()));
    try std.testing.expect(first != bank.next(key.items()).?.id);
    try std.testing.expectEqual(original, bank.find(2).?.data[0]);
}

test "footsteps stay silent through a fall and resume on the ground" {
    const area = try @import("game_fixture.zig").arenaWith(&.{});
    defer area.destroy();
    var g = @import("game.zig").Game.fresh(area);
    defer g.deinit();
    g.traveler.tips.skipPausing();
    g.pos.y += 3;
    g.motion.gait = 0.4999;
    const input = @import("hero_action.zig").Input{ .move = g.face };
    _ = takeLatest();
    var crossed = false;
    for (0..@import("sim_time.zig").ticksOf(2)) |_| {
        const before = g.motion.gait;
        g.update(input, area);
        const cue = takeLatest();
        if (g.fall != 0) {
            crossed = crossed or g.motion.footfall(before) != null;
            try std.testing.expect(cue != .footstep and cue != .splash);
        } else if (cue == .footstep) {
            try std.testing.expect(crossed);
            return;
        }
    }
    return error.NoGroundedFootstep;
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
