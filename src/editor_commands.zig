const std = @import("std");
const map_placement = @import("placement.zig");
const rl = @import("raylib");
const jitter = @import("jitter.zig");
const arena = @import("arena.zig");
const gen = @import("generation.zig");
const editor_fields = @import("editor_fields.zig");
const wardrobe = @import("wardrobe.zig");
const ui = @import("editor_ui.zig");

const Field = editor_fields.Field;
const terrain = arena.terrain;
const Placement = map_placement.Placement;
const Kind = map_placement.Kind;
const V = rl.Vector3;

const editor = @import("editor.zig");
const start_id = editor.start_id;
const Editor = editor.Editor;

pub const DetailRows = union(enum) {
    none,
    item: Action,
    crystal_name,
    destination,
    generator: gen.Style.Model,

    pub fn of(kind: Kind) DetailRows {
        if (kind.styled()) |model| return .{ .generator = model };
        if (kind.has(.destination)) return .destination;
        if (kind == .crystal) return .crystal_name;
        if (kind.holdsItem()) return .{ .item = if (kind == .chest) .set_contents else .set_item };
        return .none;
    }

    fn appendLinks(rows: DetailRows, target: *Menu) void {
        switch (rows) {
            .item => |action| target.actions.appendAssumeCapacity(action),
            .destination => target.actions.appendSliceAssumeCapacity(&.{ .name_door, .link_door }),
            .crystal_name => target.actions.appendAssumeCapacity(.name_crystal),
            .none, .generator => {},
        }
    }
};

pub const Action = enum {
    delete,
    duplicate,
    reroll,
    new_seed,
    mirror,
    make_round,
    make_angular,
    raise_ladder,
    lower_ladder,
    light_fire,
    put_out_fire,
    add_door_vines,
    remove_door_vines,
    focus,
    fill,
    drain,
    paint,
    flatten,
    start_here,
    play_here,
    fell_here,
    reverse_gate,
    set_boss,
    name_crystal,
    name_door,
    link_door,
    name_location,
    drop_on_location,
    set_item,
    set_contents,
    add_favorite,
    objects_only,

    pub const Route = enum { panel, menu, editor };

    pub fn route(a: Action) Route {
        return switch (a) {
            .play_here, .name_crystal, .name_door, .link_door, .name_location, .drop_on_location, .set_boss, .set_item, .set_contents, .add_favorite => .panel,
            .fell_here => .menu,
            .delete, .duplicate, .reroll, .new_seed, .mirror, .make_round, .make_angular, .raise_ladder, .lower_ladder, .light_fire, .put_out_fire, .add_door_vines, .remove_door_vines, .focus, .fill, .drain, .paint, .flatten, .start_here, .reverse_gate, .objects_only => .editor,
        };
    }

    pub fn routedElsewhere(comptime a: Action, comptime here: Route) noreturn {
        if (comptime a.route() == here) @compileError(@tagName(a) ++ " routes to " ++ @tagName(here) ++ " but has no handler there");
        unreachable;
    }

    pub fn label(a: Action) [:0]const u8 {
        return switch (a) {
            .reroll => "Re-roll",
            .fill => "Fill basin",
            .drain => "Drain pond",
            .paint => "Paint ground",
            .flatten => "Flatten ground",
            .start_here => "Hero start here",
            .play_here => "Play from here",
            .fell_here => "Fell from this end",
            .set_boss => "Set boss",
            .reverse_gate => "Reverse opening side",
            .add_door_vines => "Add door vines",
            .remove_door_vines => "Remove door vines",
            .name_crystal => "Name crystal",
            .name_door => "Name door",
            .link_door => "Set destination",
            .name_location => "Name location",
            .drop_on_location => "Drop on location",
            .set_item => "Set items",
            .set_contents => "Set contents",
            .add_favorite => "Add to Favorites",
            .objects_only => "Objects only",
            .delete, .duplicate, .new_seed, .mirror, .make_round, .make_angular, .raise_ladder, .lower_ladder, .light_fire, .put_out_fire, .focus => ui.tagTitle(a),
        };
    }
};

pub fn bossCandidate(kind: Kind) bool {
    return kind.foe() and kind.has(.boss);
}

pub fn firstOfKind(placements: []const Placement, kind: Kind) ?usize {
    for (placements, 0..) |p, i| if (p.kind == kind) return i;
    return null;
}

pub const kind_label_max = @import("text_format.zig").longest(Kind, kindLabel);

pub fn kindLabel(kind: Kind) [:0]const u8 {
    return switch (kind) {
        .cracked_fragment => "Pickup",
        .cave, .vine_cave, .cave_exit => "Cave door",
        .location => "Location",
        else => if (map_placement.sameTag(wardrobe.Model, kind)) |model| model.fullName() else ui.tagTitle(kind),
    };
}

pub fn extras(p: *const Placement) []const Action {
    const kind = p.kind;
    return switch (kind) {
        .cave => &.{ .new_seed, .add_door_vines },
        .vine_cave => &.{ .new_seed, .remove_door_vines },
        .boulder, .rock, .small_rocks => if (p.isDropBoulder()) &.{.new_seed} else if (p.round) &.{ .new_seed, .make_angular } else &.{ .new_seed, .make_round },
        .ladder => if (p.raised) &.{.lower_ladder} else &.{.raise_ladder},
        .brazier, .standing_torch, .wall_torch => if (p.unlit) &.{ .new_seed, .light_fire } else &.{ .new_seed, .put_out_fire },
        else => if (kind.mirrors()) &.{ .new_seed, .mirror } else if (kind.seeded()) &.{.new_seed} else &.{},
    };
}

pub const Menu = struct {
    screen: rl.Vector2,
    at: ?V,
    placement_id: ?u32 = null,
    actions: std.BoundedArray(Action, std.enums.values(Action).len) = .{},

    pub fn choose(m: Menu, e: *Editor, action: Action) !void {
        switch (action.route()) {
            .menu => switch (action) {
                .fell_here => return setFellingEnd(e, m.placement_id orelse return, m.at orelse return),
                inline else => |other| Action.routedElsewhere(other, .menu),
            },
            .editor => return e.perform(action, m.at),
            .panel => unreachable,
        }
    }
};

pub fn menu(e: *Editor, screen: rl.Vector2, picked: ?u32, ground: ?V) ?Menu {
    const live = if (picked) |id| id == start_id or e.map.at(id) != null else false;
    if (live) {
        const id = picked.?;
        if (!e.selected(id)) e.select(id, false);
        var m = Menu{ .screen = screen, .at = ground };
        if (e.selected_cells.items.len != 0) m.actions.appendAssumeCapacity(.objects_only);
        if (id != start_id) {
            m.actions.appendSliceAssumeCapacity(&.{ .delete, .duplicate, .reroll });
            if (e.map.at(id)) |p| {
                m.placement_id = id;
                m.actions.appendSliceAssumeCapacity(extras(&p));
                DetailRows.of(p.kind).appendLinks(&m);
                if (p.kind.has(.location_name)) m.actions.appendAssumeCapacity(if (p.kind == .location) .name_location else .drop_on_location);
                if (p.kind.has(.fell_from_far) and ground != null) m.actions.appendAssumeCapacity(.fell_here);
                if (p.kind == .fog_door) m.actions.appendAssumeCapacity(.set_boss);
                if (p.kind == .iron_gate) m.actions.appendAssumeCapacity(.reverse_gate);
                if (p.kind != .location) m.actions.appendAssumeCapacity(.add_favorite);
            }
        }
        m.actions.appendAssumeCapacity(.focus);
        if (ground != null) m.actions.appendAssumeCapacity(.play_here);
        return m;
    }
    const at = ground orelse return null;
    var m = Menu{ .screen = screen, .at = at };
    if (e.selectsObjects()) if (terrain.floorCell(at.x, at.z, e.map.halfX(), e.map.halfZ())) |c| if (e.cellSelected(c)) m.actions.appendAssumeCapacity(.objects_only);
    const surface = e.groundNow();
    if (surface.shallowsAt(at.x, at.z) == null) m.actions.appendAssumeCapacity(if (surface.wet(at.x, at.z)) .drain else .fill);
    m.actions.appendSliceAssumeCapacity(&.{ .paint, .flatten, .start_here, .play_here });
    return m;
}

pub fn perform(e: *Editor, action: Action, at: ?V) !void {
    switch (action) {
        .delete => try e.deleteSelection(),
        .duplicate => try e.duplicateSelection(),
        .reroll => try e.rerollSelection(),
        .new_seed, .mirror, .make_round, .make_angular, .raise_ladder, .lower_ladder, .light_fire, .put_out_fire => {
            const Extra = struct {
                action: Action,
                random: std.Random,
                fn change(c: @This(), p: *Placement) bool {
                    if (std.mem.indexOfScalar(Action, extras(p), c.action) == null) return false;
                    switch (c.action) {
                        .new_seed => p.seed = jitter.newSeed(c.random),
                        .mirror => p.shape.mirror = !p.shape.mirror,
                        .make_round, .make_angular => p.round = c.action == .make_round,
                        .raise_ladder, .lower_ladder => p.raised = c.action == .raise_ladder,
                        .light_fire, .put_out_fire => p.unlit = c.action == .put_out_fire,
                        else => unreachable,
                    }
                    return true;
                }
            };
            try e.changeSelected(.required, Extra{ .action = action, .random = e.prng.random() }, Extra.change);
        },
        .add_door_vines, .remove_door_vines => {
            const Vines = struct {
                fn change(kind: Kind, p: *Placement) bool {
                    if (p.kind == kind or p.kind.withoutVines() != .cave) return false;
                    p.kind = kind;
                    return true;
                }
            };
            try e.changeSelected(.unchanged, @as(Kind, if (action == .add_door_vines) .vine_cave else .cave), Vines.change);
        },
        .focus => e.focus(),
        .fill, .drain => if (at) |p| try e.pour(p.x, p.z, if (action == .drain) null else .clear),
        .paint, .flatten => if (at) |p| {
            try e.beginStrokeAs(false);
            e.paintHeight(p.x, p.z, action == .flatten);
            try e.endStroke();
        },
        .start_here => if (at) |p| try e.placeStart(p.x, p.z),
        .objects_only => e.clearCells(),
        .reverse_gate => {
            const Reverse = struct {
                fn change(_: void, p: *Placement) bool {
                    if (p.kind != .iron_gate) return false;
                    Field.yaw.shift(p, 180);
                    return true;
                }
            };
            try e.changeSelected(.unchanged, {}, Reverse.change);
        },
        inline else => |other| Action.routedElsewhere(other, .editor),
    }
}

fn setFellingEnd(e: *Editor, id: u32, at: V) !void {
    const p = e.map.at(id) orelse return;
    if (!p.kind.has(.fell_from_far)) return;
    const turn = arena.masonry.Turn.of(p.yaw);
    const far = turn.undo(at.x - p.x, at.z - p.z).y > 0;
    const End = struct {
        id: u32,
        far: bool,

        fn change(end: @This(), placement: *Placement) bool {
            if (placement.id != end.id or placement.fell_from_far == end.far) return false;
            placement.fell_from_far = end.far;
            return true;
        }
    };
    try e.changeSelected(.required, End{ .id = id, .far = far }, End.change);
}
