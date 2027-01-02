const std = @import("std");
const rl = @import("raylib");
const board = @import("editor_board.zig");
const control = @import("controls.zig");
const dialogue = @import("dialog_view.zig");
const editor_input = @import("editor_input.zig");
const enum_fields = @import("enum_fields.zig");
const Hover = @import("editor_tip.zig").Hover;
const hud = @import("hud.zig");
const Mood = @import("expression.zig").Mood;
const Icon = @import("prompt_text.zig").Icon;
const portraits = @import("portraits.zig");
const retro = @import("retro.zig");
const script_text = @import("editor_script_text.zig");
const text_format = @import("text_format.zig");
const ui = @import("editor_ui.zig");
const Looks = @import("wardrobe.zig").Looks;
const Viewer = @import("hero_view.zig").Viewer;
const R = rl.Rectangle.init;
const Size = ui.Size;
const Ref = portraits.Ref;
const Style = portraits.Style;
const Setting = portraits.Setting;
const Edit = script_text.Edit;
const cell = board.cell;
const modalRow = board.modalRow;
const Pass = board.Pass(Command);
const Column = board.Column(Command);

const Tab = enum { angle, light, background, filter, expression };
const End = enum { top, bottom };
const Channel = enum { red, green, blue };
const View = enum { front, three_quarter, left, right, above, below };

const Slider = union(enum) {
    setting: Setting,
    effect: portraits.Effect,
    channel: struct { end: End, color: Channel },

    fn range(slider: Slider) portraits.Range {
        return switch (slider) {
            .setting => |setting| setting.range(),
            .effect => .{ .low = 0, .high = 100 },
            .channel => .{ .low = 0, .high = 255 },
        };
    }

    fn value(slider: Slider, style: *const Style) i16 {
        return switch (slider) {
            .setting => |setting| style.value(setting),
            .effect => |effect| enum_fields.at(&style.filter, effect).*,
            .channel => |channel| @truncate(@as(i32, colorOf(style, channel.end)) >> shift(channel.color) & 0xff),
        };
    }

    fn put(slider: Slider, style: *Style, amount: i16) void {
        const limits = slider.range();
        const kept = std.math.clamp(amount, limits.low, limits.high);
        switch (slider) {
            .setting => |setting| style.put(setting, kept),
            .effect => |effect| enum_fields.at(&style.filter, effect).* = @intCast(kept),
            .channel => |channel| {
                const color = colorAt(style, channel.end);
                const at = shift(channel.color);
                color.* = color.* & ~(@as(u24, 0xff) << at) | @as(u24, @intCast(kept)) << at;
            },
        }
    }

    fn shift(color: Channel) u5 {
        return switch (color) {
            .red => 16,
            .green => 8,
            .blue => 0,
        };
    }

    fn label(slider: Slider) []const u8 {
        return switch (slider) {
            .setting => |setting| switch (setting) {
                .turn => "Turn",
                .tilt => "Tilt",
                .zoom => "Zoom",
                .across => "Move across",
                .up => "Move up",
                .key_angle => "Main light angle",
                .key_height => "Main light height",
                .key => "Main light",
                .fill => "Shadow fill",
                .rim => "Rim light",
                .brow_angle => "Brow slant",
                .brow_height => "Brow height",
                .eyes => "Eyes",
                .mouth => "Mouth",
                .mouth_open => "Mouth open",
            },
            .effect => |effect| portraits.effectName(effect),
            .channel => |channel| ui.tagTitle(channel.color),
        };
    }

    fn degrees(slider: Slider) bool {
        return slider == .setting and switch (slider.setting) {
            .turn, .tilt, .key_angle, .key_height => true,
            else => false,
        };
    }

    fn tip(slider: Slider) ?[]const u8 {
        return switch (slider) {
            .setting => |setting| switch (setting) {
                .key_angle => "Move the main light around the figure.",
                .key_height => "Raise the main light above the face or light it from below.",
                .key => "Adjust the main light without changing the fill or rim light.",
                .fill => "Brighten the side facing away from the main light.",
                .rim => "Light the outline from behind to lift the figure off the background.",
                .brow_angle => "Lower the inner brows to scowl, or raise them to look sad.",
                .eyes => "Narrow or widen the eyes.",
                .mouth => "Turn the corners of the mouth down or up.",
                else => null,
            },
            .channel => |channel| if (channel.end == .top) "Mix the upper background color. It blends into the bottom color." else "Mix the lower background color. Match the top color for a solid background.",
            .effect => |effect| switch (effect) {
                .chroma => "Separate the color channels to add colored fringes along edges.",
                .posterize => "Reduce the number of shades to turn smooth gradients into bands.",
                .dither => "Mix neighboring shades with a fine pattern of dots.",
                .gameboy => "Shift the portrait toward a limited green palette.",
                .cga => "Shift the portrait toward a bright, limited computer palette.",
                .palette => "Match the portrait colors to a palette of 16 colors.",
                .curve => "Bend the edges like a curved tube screen.",
                .bloom => "Spread a soft glow around bright details.",
                .vignette => "Darken the corners to draw attention to the center.",
                else => null,
            },
        };
    }
};

const Sliders = std.BoundedArray(Slider, @max(std.enums.values(Setting).len, std.enums.values(portraits.Effect).len, std.enums.values(End).len * std.enums.values(Channel).len));

fn settingsOf(tab: Tab) []const Setting {
    return switch (tab) {
        .angle => &.{ .turn, .tilt, .zoom, .across, .up },
        .light => &.{ .key_angle, .key_height, .key, .fill, .rim },
        .expression => &.{ .brow_angle, .brow_height, .eyes, .mouth, .mouth_open },
        .background, .filter => &.{},
    };
}

comptime {
    var placed = std.EnumSet(Setting).initEmpty();
    for (std.enums.values(Tab)) |tab| for (settingsOf(tab)) |setting| {
        if (placed.contains(setting)) @compileError("Two portrait sliders for " ++ @tagName(setting));
        placed.insert(setting);
    };
    if (placed.count() != std.enums.values(Setting).len) @compileError("Every portrait setting needs a slider on one tab");
}

fn slidersOf(tab: Tab, figure: portraits.Figure) Sliders {
    var list = Sliders{};
    switch (tab) {
        .angle, .light, .expression => {},
        .background => for (std.enums.values(End)) |end| for (std.enums.values(Channel)) |color| list.appendAssumeCapacity(.{ .channel = .{ .end = end, .color = color } }),
        .filter => for (std.enums.values(portraits.Effect)) |effect| list.appendAssumeCapacity(.{ .effect = effect }),
    }
    const face = portraits.features(figure);
    for (settingsOf(tab)) |setting| {
        const shown = switch (setting) {
            .brow_angle, .brow_height => face.brows,
            .eyes => face.eyes,
            .mouth, .mouth_open => face.mouth,
            else => true,
        };
        if (shown) list.appendAssumeCapacity(.{ .setting = setting });
    }
    return list;
}

fn colorAt(style: *Style, end: End) *u24 {
    return if (end == .top) &style.background_top else &style.background_bottom;
}

fn colorOf(style: *const Style, end: End) u24 {
    return if (end == .top) style.background_top else style.background_bottom;
}

const Destination = union(enum) { close, quit, select: Ref };

pub const Command = union(enum) {
    close,
    tab: Tab,
    select: Ref,
    find,
    save,
    save_as,
    rename,
    delete,
    confirm_delete,
    save_and_leave,
    discard,
    dismiss,
    apply_text,
    view: View,
    mood: Mood,
    preset: retro.Filter,
    color: End,
    slide: struct { slider: Slider, value: i16 },
    reset_tab,
    reset,

    pub fn fieldKind(command: Command) ?ui.FieldKind {
        return switch (command) {
            .color, .find => .edit,
            else => null,
        };
    }

    pub fn tip(command: Command) ?[]const u8 {
        return switch (command) {
            .save => "Save this portrait. Every line and speaker that uses it changes.",
            .save_as => "Save a separate version, such as an angry one. The original keeps its saved look.",
            .find => "Filter by figure or version name. Clear the search to show all portraits.",
            .delete => "Lines and speakers using this version will return to the base portrait.",
            .view => "Change turn and tilt together. Keep the current zoom and position.",
            .mood => "Set the expression, then fine-tune individual features below.",
            .preset => "Replace the filter settings for this portrait. The game’s display settings stay the same.",
            .color => "Enter a six-digit color as #RRGGBB. Match both colors for a solid background.",
            .reset_tab => "Restore only the settings on this tab.",
            .reset => "Restore every tab to its defaults. Save to update the portrait wherever it appears.",
            .slide => |change| change.slider.tip(),
            else => null,
        };
    }
};

pub const Request = enum { none, quit };

const Writing = struct {
    edit: Edit,
    target: union(enum) { create, rename, color: End },
    problem: ?[:0]const u8 = null,

    fn title(w: *const Writing) []const u8 {
        return switch (w.target) {
            .create => "Name this version",
            .rename => "Edit name",
            .color => |end| if (end == .top) "Top background color" else "Bottom background color",
        };
    }
};

const History = struct {
    const capacity = 64;
    steps: std.BoundedArray(Style, capacity) = .{},

    fn push(h: *History, style: Style) void {
        if (h.steps.len == capacity) _ = h.steps.orderedRemove(0);
        h.steps.appendAssumeCapacity(style);
    }
};

const settle_seconds = @import("editor.zig").settle_seconds;
const preview_gap = 22;

pub const Desk = struct {
    open: bool = false,
    selected: Ref = .{ .figure = .hero },
    draft: Style = .{},
    tab: Tab = .angle,
    focus: ?Slider = null,
    reveal_focus: bool = false,
    undo: History = .{},
    redo: History = .{},
    gesture: ?Style = null,
    idle: f32 = 0,
    drag: ?union(enum) { slider: Slider, turn: rl.Vector2, move: rl.Vector2 } = null,
    query: Edit = Edit.init(.{ .kind = .name }, ""),
    finding: bool = false,
    list_scroll: f32 = 0,
    detail_scroll: f32 = 0,
    list_drag: ui.Scrollbar.Drag = .{},
    detail_drag: ui.Scrollbar.Drag = .{},
    writing: ?Writing = null,
    deleting: bool = false,
    leaving: ?Destination = null,
    notice: ?struct { text: [:0]const u8, warn: bool } = null,

    pub const Modal = enum { writing, deleting, leaving };

    pub fn modal(s: *const Desk) ?Modal {
        if (s.writing != null) return .writing;
        if (s.deleting) return .deleting;
        if (s.leaving != null) return .leaving;
        return null;
    }

    pub fn show(s: *Desk, library: *const portraits.Library, ref: ?Ref) void {
        const wanted = if (ref) |r| (if (r.figure == .none) s.selected else r) else s.selected;
        s.* = .{ .open = true, .tab = s.tab };
        s.load(library, library.resolve(wanted));
    }

    fn load(s: *Desk, library: *const portraits.Library, ref: Ref) void {
        s.selected = ref;
        s.draft = library.style(ref);
        s.undo = .{};
        s.redo = .{};
        s.gesture = null;
        s.drag = null;
        s.focus = null;
        s.notice = null;
    }

    pub fn unsaved(s: *const Desk, library: *const portraits.Library) bool {
        return s.open and !std.meta.eql(s.draft, library.style(s.selected));
    }

    pub fn askToQuit(s: *Desk) void {
        s.bank();
        s.writing = null;
        s.deleting = false;
        s.leaving = .quit;
    }

    pub fn requestClose(s: *Desk, shelf: *portraits.Shelf) void {
        _ = s.applyNoticed(shelf, .close);
    }

    pub fn cancelInteraction(s: *Desk) void {
        s.bank();
        s.drag = null;
        s.list_drag = .{};
        s.detail_drag = .{};
    }

    fn begin(s: *Desk) void {
        if (s.gesture == null) s.gesture = s.draft;
        s.idle = 0;
        s.notice = null;
    }

    fn bank(s: *Desk) void {
        const before = s.gesture orelse return;
        s.gesture = null;
        if (std.meta.eql(before, s.draft)) return;
        s.undo.push(before);
        s.redo = .{};
    }

    fn step(s: *Desk, from: *History, to: *History) void {
        s.bank();
        const style = from.steps.pop() orelse return;
        to.push(s.draft);
        s.draft = style;
        s.notice = null;
    }

    fn change(s: *Desk, style: Style) void {
        s.bank();
        s.begin();
        s.draft = style;
        s.bank();
    }

    fn slide(s: *Desk, slider: Slider, value: i16) void {
        s.begin();
        slider.put(&s.draft, value);
        s.focus = slider;
    }

    pub fn update(s: *Desk, shelf: *portraits.Shelf, frame: control.Frame, size: rl.Vector2, dt: f32) Request {
        const menu = frame.menu;
        const back = menu.cancelEditing();
        if (s.writing) |*writing| {
            if (back) {
                s.writing = null;
                return .none;
            }
            const before = writing.edit.text.now.bytes;
            if (writing.edit.update(editor_input.Modifiers.sample().shortcutCtrl())) return s.applyNoticed(shelf, .apply_text);
            if (!std.mem.eql(u8, before.constSlice(), writing.edit.value())) writing.problem = null;
        } else if (s.modal() != null) {
            if (back) {
                s.dismiss();
                return .none;
            }
        } else if (back) {
            if (s.drag != null) {
                s.draft = s.gesture orelse s.draft;
                s.gesture = null;
                s.drag = null;
            } else if (s.finding) {
                s.finding = false;
                s.query = Edit.init(.{ .kind = .name }, "");
            } else return s.applyNoticed(shelf, .close);
            return .none;
        } else s.updateKeys(shelf);

        const view = hud.View.fromPixels(size);
        const l = board.Layout.init(view);
        const pointer = view.toView(frame.pointer);
        if (s.modal() == null) s.updatePreview(frame, previewBox(l), pointer);
        if (s.modal() == null and frame.wheel != 0) {
            if (rl.checkCollisionPointRec(pointer, l.left)) s.list_scroll = @max(0, s.list_scroll - frame.wheel * board.wheel_scroll);
            if (rl.checkCollisionPointRec(pointer, controlsBox(l))) s.detail_scroll = @max(0, s.detail_scroll - frame.wheel * board.wheel_scroll);
        }
        if (menu.mouse_pressed and s.finding and !rl.checkCollisionPointRec(pointer, findBox(l))) s.finding = false;
        var pass = Pass{ .view = view, .pointer = pointer, .click = menu.mouse_pressed, .menu = menu, .wheel = frame.wheel };
        s.paint(&shelf.library, &pass, null);
        const request = if (pass.command) |command| s.applyNoticed(shelf, command) else Request.none;
        if (s.drag != null and !menu.mouse_down and !frame.right_mouse.down) {
            s.drag = null;
            s.bank();
        }
        s.idle += dt;
        if (s.drag == null and s.idle > settle_seconds) s.bank();
        return request;
    }

    fn updateKeys(s: *Desk, shelf: *portraits.Shelf) void {
        if (s.finding) {
            if (s.query.update(editor_input.Modifiers.sample().shortcutCtrl())) s.finishFind(shelf);
            return;
        }
        const keys = editor_input.Input.sampleKeys(.sample());
        if (keys.contains(.save)) _ = s.applyNoticed(shelf, .save);
        if (keys.contains(.undo)) s.step(&s.undo, &s.redo);
        if (keys.contains(.redo)) s.step(&s.redo, &s.undo);
        const pressed = editor_input.typingKey;
        if (pressed(.down)) s.moveFocus(1);
        if (pressed(.up)) s.moveFocus(-1);
        const amount: i16 = if (control.shiftDown()) 10 else 1;
        if (pressed(.right)) s.nudge(amount);
        if (pressed(.left)) s.nudge(-amount);
    }

    fn finishFind(s: *Desk, shelf: *portraits.Shelf) void {
        s.finding = false;
        if (s.query.value().len == 0) return;
        for (shelf.library.refs().constSlice()) |ref| if (s.matches(&shelf.library, ref)) {
            _ = s.applyNoticed(shelf, .{ .select = ref });
            break;
        };
    }

    fn moveFocus(s: *Desk, by: i32) void {
        const sliders = slidersOf(s.tab, s.selected.figure);
        if (sliders.len == 0) return;
        const last: i32 = @intCast(sliders.len - 1);
        const at: i32 = if (s.focusIndex(&sliders)) |i| std.math.clamp(@as(i32, @intCast(i)) + by, 0, last) else if (by > 0) 0 else last;
        s.focus = sliders.get(@intCast(at));
        s.reveal_focus = true;
    }

    fn focusIndex(s: *const Desk, sliders: *const Sliders) ?usize {
        const focus = s.focus orelse return null;
        for (sliders.constSlice(), 0..) |slider, i| if (std.meta.eql(slider, focus)) return i;
        return null;
    }

    fn nudge(s: *Desk, by: i16) void {
        const slider = s.focus orelse return;
        s.slide(slider, slider.value(&s.draft) + by);
        s.reveal_focus = true;
    }

    fn updatePreview(s: *Desk, frame: control.Frame, box: rl.Rectangle, pointer: rl.Vector2) void {
        if (s.drag) |drag| if (s.gesture) |start| switch (drag) {
            .slider => {},
            .turn => |from| {
                const moved = pointer.subtract(from).scale(180 / box.width);
                s.draft.turn = wrapDegrees(@as(f32, @floatFromInt(start.turn)) - moved.x);
                s.draft.put(.tilt, whole(@as(f32, @floatFromInt(start.tilt)) + moved.y));
            },
            .move => |from| {
                const moved = pointer.subtract(from).scale(100 / box.width);
                s.draft.put(.across, whole(@as(f32, @floatFromInt(start.across)) + moved.x));
                s.draft.put(.up, whole(@as(f32, @floatFromInt(start.up)) - moved.y));
            },
        };
        if (!rl.checkCollisionPointRec(pointer, box)) return;
        const right = frame.right_mouse.pressed;
        if (frame.menu.mouse_pressed or right) {
            s.bank();
            s.begin();
            s.drag = if (right) .{ .move = pointer } else .{ .turn = pointer };
        } else if (frame.wheel != 0 and s.drag == null) {
            s.begin();
            s.draft.put(.zoom, whole(@as(f32, @floatFromInt(s.draft.zoom)) * std.math.pow(f32, 1.1, frame.wheel)));
        }
    }

    fn matches(s: *const Desk, library: *const portraits.Library, ref: Ref) bool {
        if (s.query.value().len == 0) return true;
        var name: portraits.NameBuffer = undefined;
        return std.ascii.indexOfIgnoreCase(library.name(ref, &name), s.query.value()) != null;
    }

    fn dismiss(s: *Desk) void {
        s.writing = null;
        s.deleting = false;
        s.leaving = null;
    }

    fn applyNoticed(s: *Desk, shelf: *portraits.Shelf, command: Command) Request {
        return s.apply(shelf, command) catch |err| {
            if (s.writing) |*writing| {
                writing.problem = portraits.saveProblem(err);
            } else {
                s.dismiss();
                s.notice = .{ .text = portraits.saveProblem(err), .warn = true };
            }
            return .none;
        };
    }

    fn save(s: *Desk, shelf: *portraits.Shelf) !void {
        s.bank();
        var next = shelf.library;
        next.put(s.selected, s.draft);
        try shelf.replace(&next);
        s.notice = .{ .text = "Portrait saved.", .warn = false };
    }

    fn write(s: *Desk, target: @FieldType(Writing, "target"), kind: @FieldType(@FieldType(Edit, "field"), "kind"), text: []const u8) void {
        s.bank();
        s.writing = .{ .edit = Edit.init(.{ .kind = kind }, text), .target = target };
        while (rl.getCharPressed() > 0) {}
    }

    fn go(s: *Desk, library: *const portraits.Library, destination: Destination) Request {
        defer s.leaving = null;
        switch (destination) {
            .close => s.open = false,
            .select => |ref| s.load(library, ref),
            .quit => return .quit,
        }
        return .none;
    }

    fn apply(s: *Desk, shelf: *portraits.Shelf, command: Command) !Request {
        const library = &shelf.library;
        s.notice = null;
        switch (command) {
            .close, .select => {
                s.bank();
                const destination: Destination = if (command == .close) .close else .{ .select = command.select };
                if (command == .select and std.meta.eql(command.select, s.selected)) return .none;
                if (!s.unsaved(library)) return s.go(library, destination);
                s.leaving = destination;
            },
            .tab => |tab| {
                s.tab = tab;
                s.focus = null;
                s.detail_scroll = 0;
            },
            .find => s.finding = true,
            .save => try s.save(shelf),
            .save_as => s.write(.create, .name, ""),
            .rename => s.write(.rename, .name, library.versionOf(s.selected).?.name.constSlice()),
            .delete => s.deleting = true,
            .confirm_delete => {
                var next = shelf.library;
                next.remove(s.selected.version);
                try shelf.replace(&next);
                s.deleting = false;
                s.load(library, .{ .figure = s.selected.figure });
            },
            .save_and_leave => {
                try s.save(shelf);
                return s.go(library, s.leaving.?);
            },
            .discard => {
                s.load(library, s.selected);
                return s.go(library, s.leaving.?);
            },
            .dismiss => s.dismiss(),
            .apply_text => {
                const writing = &s.writing.?;
                const text = writing.edit.value();
                if (!writing.edit.valid()) return .none;
                var next = shelf.library;
                switch (writing.target) {
                    .create => {
                        const added = try next.add(s.selected.figure, text, s.draft);
                        try shelf.replace(&next);
                        s.load(library, added);
                    },
                    .rename => {
                        try next.rename(s.selected.version, text);
                        try shelf.replace(&next);
                    },
                    .color => |end| {
                        var style = s.draft;
                        colorAt(&style, end).* = script_text.parseColor(text).?;
                        s.change(style);
                    },
                }
                s.writing = null;
            },
            .view => |view| {
                var style = s.draft;
                const turn: i16, const tilt: i16 = viewAngles(view);
                style.put(.turn, turn);
                style.put(.tilt, tilt);
                s.change(style);
            },
            .mood => |mood| {
                var style = s.draft;
                style.putMood(mood);
                s.change(style);
            },
            .preset => |preset| {
                var style = s.draft;
                style.filter = portraits.presetFilter(preset);
                s.change(style);
            },
            .color => |end| {
                var buffer: script_text.color_text.Buffer = undefined;
                s.write(.{ .color = end }, .color, script_text.color_text.print(&buffer, .{colorOf(&s.draft, end)}));
                s.writing.?.edit.text.selectAll();
            },
            .slide => |to| {
                if (s.drag == null) {
                    s.bank();
                    s.drag = .{ .slider = to.slider };
                }
                s.slide(to.slider, to.value);
            },
            .reset_tab => s.change(s.resetTab()),
            .reset => s.change(.{}),
        }
        return .none;
    }

    fn resetTab(s: *const Desk) Style {
        var style = s.draft;
        if (s.tab == .expression) style.putMood(.neutral);
        for (slidersOf(s.tab, s.selected.figure).constSlice()) |slider| slider.put(&style, slider.value(&.{}));
        return style;
    }

    pub fn draw(s: *Desk, library: *const portraits.Library, font: rl.Font, viewer: *Viewer, looks: Looks, pad: bool, hover: *Hover) void {
        const image = viewer.portrait(s.selected.figure, looks, &s.draft) catch null;
        const view = hud.View.begin();
        defer rl.endMode2D();
        var pass = Pass{ .view = view, .pointer = view.toView(rl.getMousePosition()), .font = font, .pad = pad, .tips = hover };
        s.paint(library, &pass, image);
    }

    fn paint(s: *Desk, library: *const portraits.Library, p: *Pass, image: ?rl.Texture2D) void {
        const l = board.Layout.init(p.view);
        const covered = s.modal() != null;
        const click = board.cover(l, p, covered);
        s.paintHeader(library, p, l);
        s.paintList(library, p, l);
        for (std.enums.values(Tab), 0..) |tab, i| p.button(cell(tabRow(l), std.enums.values(Tab).len, i), ui.tagTitle(tab), .{ .tab = tab }, tab == s.tab);
        if (p.font != null) if (image) |texture| dialogue.drawPortrait(texture, previewBox(l), 1);
        const box = controlsBox(l);
        var measure = Pass{ .view = p.view, .pointer = .zero(), .blocked = true };
        var content = Column.init(box, 0);
        s.paintControls(&measure, &content);
        if (s.reveal_focus) if (content.focused) |row| {
            s.detail_scroll = board.reveal(box, row, s.detail_scroll);
        };
        s.reveal_focus = false;
        s.detail_scroll = p.scrollbar(box, content.y - box.y, s.detail_scroll, &s.detail_drag);
        p.clip(box);
        var column = Column.init(box, s.detail_scroll);
        s.paintControls(p, &column);
        p.unclip();
        if (!covered) s.paintCommands(p, l);
        board.uncover(p, covered, click);
        if (covered and p.font != null) ui.dim(p.view);
        if (s.writing) |*writing| board.paintEdit(&writing.edit, p, l, writing.title(), writing.problem);
        if (s.deleting) s.paintDelete(library, p, l);
        if (s.leaving != null) s.paintLeaving(library, p, l);
    }

    fn paintHeader(s: *const Desk, library: *const portraits.Library, p: *Pass, l: board.Layout) void {
        const x = l.bounds.x + board.inset;
        const right = l.bounds.x + l.bounds.width - board.inset;
        const changed = s.unsaved(library);
        p.text("Portraits", R(x, l.bounds.y + 16, 240, 33), Size.title, ui.pen);
        p.button(R(right - 114, l.bounds.y + 19, 114, board.row_height), "Back", .close, false);
        var buffer: portraits.NameBuffer = undefined;
        const buttons = R(right - header_buttons_width, l.bounds.y + 58, header_buttons_width, board.row_height);
        const name = R(x, buttons.y, buttons.x - x - board.gutter, buttons.height);
        const shown = library.name(s.selected, &buffer);
        var marked: [@typeInfo(portraits.NameBuffer).array.len + 3]u8 = undefined;
        p.text(if (changed) std.fmt.bufPrint(&marked, "{s}  *", .{shown}) catch shown else shown, name, Size.subheading, ui.chosen);
        const version = library.versionOf(s.selected) != null;
        p.button(cell(buttons, 4, 0), "Save", if (changed) .save else null, true);
        p.button(cell(buttons, 4, 1), "Save as new", .save_as, false);
        p.button(cell(buttons, 4, 2), "Rename", if (version) .rename else null, false);
        p.button(cell(buttons, 4, 3), "Delete", if (version) .delete else null, false);
    }

    fn paintList(s: *Desk, library: *const portraits.Library, p: *Pass, l: board.Layout) void {
        const find = findBox(l);
        if (s.finding) p.typing = .{ .at = .find, .edit = &s.query };
        p.fieldInput(find, "Search", s.query.value(), "Find a portrait", .find);
        var refs = library.refs();
        if (s.query.value().len != 0) {
            var n: usize = 0;
            for (refs.constSlice()) |ref| if (s.matches(library, ref)) {
                refs.buffer[n] = ref;
                n += 1;
            };
            refs.len = @intCast(n);
        }
        const height = @as(f32, @floatFromInt(refs.len)) * board.row_step;
        s.list_scroll = p.scrollbar(l.sidebar, height, s.list_scroll, &s.list_drag);
        p.clip(l.sidebar);
        defer p.unclip();
        var list = Column.init(l.sidebar, s.list_scroll);
        if (refs.len == 0) p.text("No matches. Try fewer letters.", list.row(), Size.small, ui.muted);
        for (refs.constSlice()) |ref| {
            var row = list.row();
            const indent: f32 = if (ref.version == 0) 0 else 16;
            row.x += indent;
            row.width -= indent;
            if (!p.visible(row)) continue;
            var buffer: portraits.NameBuffer = undefined;
            p.button(row, library.name(ref, &buffer), .{ .select = ref }, std.meta.eql(ref, s.selected));
        }
    }

    fn paintControls(s: *const Desk, p: *Pass, col: *Column) void {
        switch (s.tab) {
            .angle => presets(p, col, View, "view", 3),
            .expression => if (portraits.features(s.selected.figure).mouth) {
                presets(p, col, Mood, "mood", 3);
            } else {
                p.text("This figure has no face to change.", col.row(), Size.body, ui.muted);
                return;
            },
            .filter => presets(p, col, retro.Filter, "preset", 3),
            .light, .background => {},
        }
        for (slidersOf(s.tab, s.selected.figure).constSlice()) |slider| {
            if (slider == .channel and slider.channel.color == .red) s.paintColor(p, col, slider.channel.end);
            const row = col.row();
            if (s.focus) |focus| if (std.meta.eql(focus, slider)) {
                col.focused = row;
            };
            s.paintSlider(p, row, slider);
        }
        col.gap(6);
        const row = col.row();
        const plain = Style{};
        p.button(cell(row, 2, 0), switch (s.tab) {
            .angle => "Reset angle",
            .light => "Reset light",
            .background => "Reset background",
            .filter => "Clear filter",
            .expression => "Reset expression",
        }, if (std.meta.eql(s.resetTab(), s.draft)) null else .reset_tab, false);
        p.button(cell(row, 2, 1), "Reset portrait", if (std.meta.eql(s.draft, plain)) null else .reset, false);
    }

    fn paintColor(s: *const Desk, p: *Pass, col: *Column, end: End) void {
        const row = col.row();
        const color = colorOf(&s.draft, end);
        var buffer: script_text.color_text.Buffer = undefined;
        p.text(if (end == .top) "Top" else "Bottom", R(row.x, row.y, 80, row.height), Size.subheading, ui.pen);
        const swatch = R(row.x + 84, row.y, 46, row.height);
        if (p.font != null and p.visible(swatch)) rl.drawRectangleRec(swatch, @import("wardrobe.zig").hexColor(color, 255));
        const x = swatch.x + swatch.width + board.gutter;
        p.button(R(x, row.y, row.x + row.width - x, row.height), script_text.color_text.print(&buffer, .{color}), .{ .color = end }, false);
    }

    fn paintSlider(s: *const Desk, p: *Pass, row: rl.Rectangle, slider: Slider) void {
        const degree = "°";
        const value_text = text_format.Format("{d}{s}", .{ i16, degree.len });
        var buffer: value_text.Buffer = undefined;
        const value = slider.value(&s.draft);
        const limits = slider.range();
        const range = ui.Range{ .lo = @floatFromInt(limits.low), .hi = @floatFromInt(limits.high), .step = 1 };
        const held = if (s.drag) |drag| drag == .slider and std.meta.eql(drag.slider, slider) else false;
        const focused = if (s.focus) |focus| std.meta.eql(focus, slider) else false;
        p.help(row, slider.tip());
        const unit = if (slider.degrees()) degree else if (slider == .channel) "" else "%";
        const at = p.slider(row, slider.label(), value_text.print(&buffer, .{ value, unit }), range, @floatFromInt(value), held, focused) orelse return;
        p.command = .{ .slide = .{ .slider = slider, .value = whole(at) } };
    }

    fn paintCommands(s: *const Desk, p: *Pass, l: board.Layout) void {
        const bottom = board.commandRow(l);
        if (s.notice) |notice| return p.text(notice.text, bottom, Size.body, if (notice.warn) ui.warn else ui.moss_ink);
        if (p.font == null) return;
        var row = hud.CommandRow{ .pad = p.pad };
        row.bind(control.bindings.back, "Back");
        if (!p.pad) {
            row.action(comptime Icon.left.text(), "Turn");
            row.action(comptime Icon.right.text(), "Move");
            row.action(comptime Icon.wheel.text(), "Zoom");
            row.vertical("Choose slider");
            if (s.focus != null) row.horizontal("Adjust");
            row.add(comptime ui.keyHint(.save));
            if (s.undo.steps.len > 0) row.add(comptime ui.keyHint(.undo));
            if (s.redo.steps.len > 0) row.add(comptime ui.keyHint(.redo));
        }
        row.draw(bottom, ui.muted);
    }

    fn paintDelete(s: *const Desk, library: *const portraits.Library, p: *Pass, l: board.Layout) void {
        const panel = l.modal(560, 208);
        var buffer: portraits.NameBuffer = undefined;
        const base_text = text_format.Format("Lines and speakers using it will show {s} instead. You can’t undo this.", .{portraits.longest_figure});
        var warning: base_text.Buffer = undefined;
        board.paintDelete(p, panel, "Delete portrait?", library.name(s.selected, &buffer), base_text.print(&warning, .{portraits.figureName(s.selected.figure)}), .dismiss);
    }

    fn paintLeaving(s: *const Desk, library: *const portraits.Library, p: *Pass, l: board.Layout) void {
        const panel = l.modal(560, 178);
        var buffer: portraits.NameBuffer = undefined;
        board.paintQuestion(p, panel, "Save portrait changes?", library.name(s.selected, &buffer));
        const row = modalRow(panel, 118, board.row_height);
        p.button(cell(row, 3, 0), "Save", .save_and_leave, true);
        p.button(cell(row, 3, 1), "Discard", .discard, false);
        p.button(cell(row, 3, 2), "Cancel", .dismiss, false);
    }
};

const header_buttons_width = 520;

fn presets(p: *Pass, col: *Column, comptime E: type, comptime command: []const u8, comptime columns: usize) void {
    const values = std.enums.values(E);
    const first = col.take(@as(f32, @floatFromInt(ui.gridRows(values.len, columns))) * board.row_step);
    for (values, 0..) |value, i| {
        const box = ui.gridCell(R(first.x, first.y, first.width, board.row_height), board.row_step, board.gutter, columns, i);
        p.button(box, if (@hasDecl(E, "displayName")) value.displayName() else ui.tagTitle(value), @unionInit(Command, command, value), false);
    }
}

// The default framing already turns the figure a little, so a true front view turns it back.
fn viewAngles(view: View) struct { i16, i16 } {
    const front = -13;
    return switch (view) {
        .front => .{ front, 0 },
        .three_quarter => .{ 25, 0 },
        .left => .{ front - 90, 0 },
        .right => .{ front + 90, 0 },
        .above => .{ 0, 35 },
        .below => .{ 0, -25 },
    };
}

fn whole(value: f32) i16 {
    return @intFromFloat(@round(std.math.clamp(value, -1000, 1000)));
}

fn wrapDegrees(degrees: f32) i16 {
    return whole(@mod(degrees + 180, 360) - 180);
}

fn findBox(l: board.Layout) rl.Rectangle {
    return R(l.left.x, l.left.y, l.left.width, board.row_height);
}

fn tabRow(l: board.Layout) rl.Rectangle {
    return R(l.right.x, l.right.y, l.right.width, board.row_height);
}

fn workArea(l: board.Layout) rl.Rectangle {
    const top = 46;
    return R(l.right.x, l.right.y + top, l.right.width, l.right.height - top);
}

fn previewBox(l: board.Layout) rl.Rectangle {
    const area = workArea(l);
    const side = @min(area.height - 8, area.width * 0.48);
    return R(area.x + 4, area.y + 4, side, side);
}

fn controlsBox(l: board.Layout) rl.Rectangle {
    const area = workArea(l);
    const preview = previewBox(l);
    const x = preview.x + preview.width + preview_gap;
    return R(x, area.y, area.x + area.width - x, area.height);
}

const testing = std.testing;
const test_size = hud.View.reference;

fn mouse(menu: control.MenuInput, at: rl.Vector2) control.Frame {
    return .{ .menu = menu, .pointer = .init(at.x, at.y) };
}

fn dragMouse(desk: *Desk, shelf: *portraits.Shelf, from: rl.Vector2, to: rl.Vector2) void {
    _ = desk.update(shelf, mouse(.{ .mouse_pressed = true, .mouse_down = true }, from), test_size, 0.01);
    _ = desk.update(shelf, mouse(.{ .mouse_down = true }, to), test_size, 0.01);
    _ = desk.update(shelf, mouse(.{ .mouse_released = true }, to), test_size, 0.01);
}

test "saving a new version leaves the original portrait alone and its lines pick between them" {
    var shelf = portraits.Shelf{};
    var desk = Desk{};
    desk.show(&shelf.library, .{ .figure = .pib });
    _ = try desk.apply(&shelf, .{ .mood = .angry });
    _ = try desk.apply(&shelf, .{ .preset = .crt });
    const mad = desk.draft;
    _ = try desk.apply(&shelf, .save_as);
    desk.writing.?.edit = Edit.init(.{ .kind = .name }, "mad");
    _ = try desk.apply(&shelf, .apply_text);
    var name: portraits.NameBuffer = undefined;
    try testing.expectEqualStrings("Pib (mad)", shelf.library.name(desk.selected, &name));
    try testing.expectEqual(mad, shelf.library.style(desk.selected));
    try testing.expectEqual(Style{}, shelf.library.style(.{ .figure = .pib }));
    try testing.expect(!desk.unsaved(&shelf.library));

    _ = try desk.apply(&shelf, .save_as);
    desk.writing.?.edit = Edit.init(.{ .kind = .name }, "MAD");
    _ = desk.applyNoticed(&shelf, .apply_text);
    try testing.expect(desk.writing.?.problem != null and shelf.library.versions.len == 1);
    _ = try desk.apply(&shelf, .dismiss);

    _ = try desk.apply(&shelf, .delete);
    _ = try desk.apply(&shelf, .confirm_delete);
    try testing.expectEqual(Ref{ .figure = .pib }, desk.selected);
    try testing.expectEqual(@as(usize, 0), shelf.library.versions.len);
}

test "resetting the expression clears a mood on every figure, even the parts it has no sliders for" {
    var shelf = portraits.Shelf{};
    for (std.enums.values(portraits.Figure)) |figure| {
        var desk = Desk{ .tab = .expression };
        desk.show(&shelf.library, .{ .figure = figure });
        desk.tab = .expression;
        for (std.enums.values(Mood)) |mood| {
            _ = try desk.apply(&shelf, .{ .mood = mood });
            _ = try desk.apply(&shelf, .reset_tab);
            try testing.expectEqual(Style{}, desk.draft);
        }
    }
}

test "leaving an edited portrait asks first, and discard keeps the saved look" {
    var shelf = portraits.Shelf{};
    var desk = Desk{};
    desk.show(&shelf.library, .{ .figure = .luido });
    _ = try desk.apply(&shelf, .{ .mood = .sad });
    _ = try desk.apply(&shelf, .{ .select = .{ .figure = .rat } });
    try testing.expectEqual(.luido, desk.selected.figure);
    try testing.expectEqual(.leaving, desk.modal().?);
    _ = try desk.apply(&shelf, .discard);
    try testing.expectEqual(.rat, desk.selected.figure);
    try testing.expectEqual(Style{}, shelf.library.style(.{ .figure = .luido }));

    _ = try desk.apply(&shelf, .{ .preset = .vhs });
    desk.askToQuit();
    try testing.expectEqual(Request.quit, try desk.apply(&shelf, .save_and_leave));
    try testing.expectEqual(portraits.presetFilter(.vhs), shelf.library.style(.{ .figure = .rat }).filter);
    _ = try desk.apply(&shelf, .close);
    try testing.expect(!desk.open);
}

test "finishing an empty portrait search keeps the edited portrait" {
    var shelf = portraits.Shelf{};
    var desk = Desk{};
    const last = shelf.library.refs().get(shelf.library.refs().len - 1);
    desk.show(&shelf.library, last);
    _ = try desk.apply(&shelf, .{ .mood = .sad });
    desk.finding = true;
    desk.finishFind(&shelf);
    try testing.expect(!desk.finding and desk.modal() == null);
    try testing.expectEqual(last, desk.selected);

    _ = try desk.apply(&shelf, .reset);
    var name: portraits.NameBuffer = undefined;
    const first = shelf.library.refs().get(0);
    desk.query.text.insert(shelf.library.name(first, &name), true);
    desk.finding = true;
    desk.finishFind(&shelf);
    try testing.expectEqual(first, desk.selected);
}

test "dragging the preview turns the figure all the way round and undoes as one step" {
    var shelf = portraits.Shelf{};
    var desk = Desk{};
    desk.show(&shelf.library, .{ .figure = .golem });
    const box = previewBox(board.Layout.init(hud.View.fromPixels(test_size)));
    const middle = rl.Vector2.init(box.x + box.width / 2, box.y + box.height / 2);
    for (0..5) |i| {
        dragMouse(&desk, &shelf, middle, .init(middle.x + box.width / 2, middle.y));
        try testing.expectEqual(wrapDegrees(-90 * @as(f32, @floatFromInt(i + 1))), desk.draft.turn);
    }
    try testing.expectEqual(@as(usize, 5), desk.undo.steps.len);
    const turned = desk.draft;
    desk.step(&desk.undo, &desk.redo);
    try testing.expectEqual(wrapDegrees(-360), desk.draft.turn);
    desk.step(&desk.redo, &desk.undo);
    try testing.expectEqual(turned, desk.draft);
}

test "every slider on every tab reaches both ends by dragging and stays in range" {
    var shelf = portraits.Shelf{};
    const l = board.Layout.init(hud.View.fromPixels(test_size));
    const box = controlsBox(l);
    for (std.enums.values(Tab)) |tab| {
        var desk = Desk{};
        desk.show(&shelf.library, .{ .figure = .pib });
        _ = try desk.apply(&shelf, .{ .tab = tab });
        const sliders = slidersOf(tab, .pib);
        try testing.expect(sliders.len > 0);
        for (sliders.constSlice()) |slider| {
            const row = findSlider(&desk, &shelf.library, slider) orelse return error.SliderHidden;
            const track = Pass.sliderTrack(row);
            try testing.expect(track.x >= box.x and track.x + track.width <= box.x + box.width);
            const y = track.y + track.height / 2;
            dragMouse(&desk, &shelf, .init(track.x + track.width / 2, y), .init(track.x + track.width + 500, y));
            try testing.expectEqual(slider.range().high, slider.value(&desk.draft));
            dragMouse(&desk, &shelf, .init(track.x + track.width / 2, y), .init(track.x - 500, y));
            try testing.expectEqual(slider.range().low, slider.value(&desk.draft));
        }
        _ = try desk.apply(&shelf, .reset);
        try testing.expectEqual(Style{}, desk.draft);
    }
}

fn findSlider(desk: *Desk, library: *const portraits.Library, slider: Slider) ?rl.Rectangle {
    const l = board.Layout.init(hud.View.fromPixels(test_size));
    const box = controlsBox(l);
    const width = Column.init(box, 0).width();
    desk.detail_scroll = 0;
    while (true) {
        var y = box.y + 2;
        while (y < box.y + box.height) : (y += 4) {
            const track = Pass.sliderTrack(R(box.x, y, width, board.row_height));
            var pass = Pass{ .view = hud.View.fromPixels(test_size), .pointer = .init(track.x + track.width / 2, y), .click = true, .menu = .{ .mouse_pressed = true, .mouse_down = true } };
            const scroll = desk.detail_scroll;
            desk.paint(library, &pass, null);
            desk.detail_scroll = scroll;
            const command = pass.command orelse continue;
            if (command == .slide and std.meta.eql(command.slide.slider, slider)) return R(box.x, y - board.row_height / 2 + 4, width, board.row_height);
        }
        const before = desk.detail_scroll;
        desk.detail_scroll += box.height / 2;
        var pass = Pass{ .view = hud.View.fromPixels(test_size), .pointer = .zero() };
        desk.paint(library, &pass, null);
        if (desk.detail_scroll == before) return null;
    }
}

test "stepping through the sliders keeps the focused one in view" {
    var shelf = portraits.Shelf{};
    for ([_]rl.Vector2{ @import("menu.zig").min_window, test_size }) |size| {
        const view = hud.View.fromPixels(size);
        const box = controlsBox(board.Layout.init(view));
        for (std.enums.values(Tab)) |tab| {
            var desk = Desk{};
            desk.show(&shelf.library, .{ .figure = .pib });
            _ = try desk.apply(&shelf, .{ .tab = tab });
            for ([_]i32{ 1, -1 }) |by| for (0..slidersOf(tab, .pib).len) |_| {
                desk.moveFocus(by);
                var pass = Pass{ .view = view, .pointer = .zero() };
                desk.paint(&shelf.library, &pass, null);
                var column = Column.init(box, desk.detail_scroll);
                desk.paintControls(&pass, &column);
                const row = column.focused.?;
                try testing.expect(row.y >= box.y - 0.01 and row.y + row.height <= box.y + box.height + 0.01);
            };
        }
    }
}

test "a figure without a face offers no expression sliders" {
    for (std.enums.values(portraits.Figure)) |figure| {
        const face = portraits.features(figure);
        const count: usize = 2 * @as(usize, @intFromBool(face.brows)) + @intFromBool(face.eyes) + 2 * @as(usize, @intFromBool(face.mouth));
        try testing.expectEqual(count, slidersOf(.expression, figure).len);
    }
}

test "the portraits layout keeps the preview and controls apart at the smallest window" {
    for ([_]rl.Vector2{ @import("menu.zig").min_window, hud.View.reference, .init(1920, 1080), .init(3440, 1440) }) |size| {
        const l = board.Layout.init(hud.View.fromPixels(size));
        const preview = previewBox(l);
        const box = controlsBox(l);
        try testing.expect(preview.width >= 300);
        try testing.expect(box.width >= 280 and box.x > preview.x + preview.width);
        try testing.expect(box.x + box.width <= l.bounds.x + l.bounds.width - board.inset + 0.01);
        try testing.expect(preview.y + preview.height <= l.right.y + l.right.height);
    }
}
