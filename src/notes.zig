const std = @import("std");
const map_names = @import("map_names.zig");
const Slots = @import("saved_slots.zig").Slots;

pub const max_title = map_names.name_capacity;
pub const max_body = 2048;

const separator = ':';

pub const Text = struct { title: [:0]const u8, body: []const u8 };

const Library = struct {
    lock: std.Thread.Mutex = .{},
    arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator),
    texts: std.StringHashMapUnmanaged(*const Text) = .{},

    fn intern(shelf: *Library, title: []const u8, body: []const u8) !*const Text {
        shelf.lock.lock();
        defer shelf.lock.unlock();
        var buf: [max_title + 1 + max_body]u8 = undefined;
        const key = std.fmt.bufPrint(&buf, "{s}\n{s}", .{ title, body }) catch unreachable;
        if (shelf.texts.get(key)) |known| return known;
        const gpa = shelf.arena.allocator();
        const kept = try gpa.dupe(u8, key);
        const text = try gpa.create(Text);
        text.* = .{ .title = try gpa.dupeZ(u8, title), .body = kept[title.len + 1 ..] };
        try shelf.texts.put(gpa, kept, text);
        return text;
    }
};

// Kept until exit, so placements, undo history and saves can share a note by pointer.
var library: Library = .{};

pub const Note = struct {
    text: *const Text,

    const Wire = struct { title: []const u8, body: []const u8 };

    pub fn of(heading: []const u8, prose: []const u8) error{ InvalidNote, OutOfMemory }!Note {
        if (!map_names.validTitle(heading) or !validBody(prose)) return error.InvalidNote;
        return .{ .text = try library.intern(heading, prose) };
    }

    pub fn title(note: Note) [:0]const u8 {
        return note.text.title;
    }

    pub fn body(note: Note) []const u8 {
        return note.text.body;
    }

    pub fn write(note: Note, out: anytype) !void {
        try out.print("{%}{c}{%}", .{ std.Uri.Component{ .raw = note.title() }, separator, std.Uri.Component{ .raw = note.body() } });
    }

    pub fn read(encoded: []const u8) error{ MissingValue, ValueOutOfRange, OutOfMemory }!Note {
        const split = std.mem.indexOfScalar(u8, encoded, separator) orelse return error.MissingValue;
        var title_buf: [3 * max_title]u8 = undefined;
        var body_buf: [3 * max_body]u8 = undefined;
        if (split > title_buf.len or encoded.len - split - 1 > body_buf.len) return error.ValueOutOfRange;
        const heading = std.Uri.percentDecodeBackwards(&title_buf, encoded[0..split]);
        const prose = std.Uri.percentDecodeBackwards(&body_buf, encoded[split + 1 ..]);
        return of(heading, prose) catch |err| switch (err) {
            error.InvalidNote => error.ValueOutOfRange,
            error.OutOfMemory => error.OutOfMemory,
        };
    }

    pub fn jsonStringify(note: Note, jw: anytype) !void {
        try jw.write(Wire{ .title = note.title(), .body = note.body() });
    }

    pub fn jsonParse(gpa: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Note {
        const wire = try std.json.innerParse(Wire, gpa, source, options);
        return of(wire.title, wire.body) catch |err| switch (err) {
            error.InvalidNote => error.UnexpectedToken,
            error.OutOfMemory => error.OutOfMemory,
        };
    }
};

fn validBody(text: []const u8) bool {
    if (text.len > max_body) return false;
    var points = (std.unicode.Utf8View.init(text) catch return false).iterator();
    while (points.nextCodepoint()) |point| if (point != '\n' and !map_names.printable(point)) return false;
    return true;
}

pub const Collection = struct {
    const limit = 256;

    // An optional Note takes twice the room in every checkpoint.
    const blank = Note{ .text = &.{ .title = "", .body = "" } };

    slots: Slots(Note, limit, blank) = .{},

    pub fn held(c: *const Collection) []const Note {
        return c.slots.held();
    }

    pub fn collect(c: *Collection, note: Note) bool {
        const kept = c.held();
        for (kept) |entry| if (std.meta.eql(entry, note)) return true;
        if (kept.len == limit) return false;
        c.slots.items[kept.len] = note;
        return true;
    }
};

test "equal notes are one note and any text survives the map and save formats" {
    const gpa = std.testing.allocator;
    const body = "Day 3: the door's 50% rust.\n\nThey took Élan = \"gone\" # maybe";
    const note = try Note.of("Prisoner's Diary", body);
    try std.testing.expectEqual(note, try Note.of("Prisoner's Diary", body));
    try std.testing.expect(!std.meta.eql(note, try Note.of("Prisoner's Diary", "")));
    var encoded = std.ArrayList(u8).init(gpa);
    defer encoded.deinit();
    try note.write(encoded.writer());
    try std.testing.expect(std.mem.indexOfAny(u8, encoded.items, " \t\n=") == null);
    try std.testing.expectEqual(note, try Note.read(encoded.items));
    const json = try std.json.stringifyAlloc(gpa, note, .{});
    defer gpa.free(json);
    const parsed = try std.json.parseFromSlice(Note, gpa, json, .{});
    defer parsed.deinit();
    try std.testing.expectEqual(note, parsed.value);
}

test "the longest note fits and a missing title, stray control or overlong text is refused" {
    const longest = try Note.of("é" ** (max_title / 2), "é" ** (max_body / 2));
    var encoded = std.ArrayList(u8).init(std.testing.allocator);
    defer encoded.deinit();
    try longest.write(encoded.writer());
    try std.testing.expectEqual(longest, try Note.read(encoded.items));
    try std.testing.expectError(error.InvalidNote, Note.of("", "Body"));
    try std.testing.expectError(error.InvalidNote, Note.of("x" ** (max_title + 1), ""));
    try std.testing.expectError(error.InvalidNote, Note.of("Two\nlines", ""));
    try std.testing.expectError(error.InvalidNote, Note.of("Note", "x" ** (max_body + 1)));
    try std.testing.expectError(error.InvalidNote, Note.of("Note", "\x07"));
    try std.testing.expectError(error.MissingValue, Note.read("Title"));
    try std.testing.expectError(error.ValueOutOfRange, Note.read(":Body"));
}

test "a collection keeps one copy of each note in the order found" {
    var c = Collection{};
    const first = try Note.of("First", "");
    const second = try Note.of("Second", "");
    for ([_]Note{ first, second, first }) |note| try std.testing.expect(c.collect(note));
    try std.testing.expectEqualSlices(Note, &.{ first, second }, c.held());
}
