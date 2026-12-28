const std = @import("std");
const map_files = @import("src/map_files.zig");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const macos_sdk = if (target.result.os.tag == .macos)
        b.lazyDependency("xcode_frameworks", .{}) orelse return
    else
        null;
    const raylib = b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
        .linux_display_backend = .X11,
        .raudio = false,
    });
    const root = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .strip = b.option(bool, "strip", "Remove debug information from playtest builds"),
        .imports = &.{
            .{ .name = "worlds", .module = bundledWorlds(b, target.result.os.tag) },
            .{ .name = "raylib", .module = raylib.module("raylib") },
        },
    });
    const library = raylib.artifact("raylib");
    if (macos_sdk) |sdk| {
        root.addSystemFrameworkPath(sdk.path("Frameworks"));
        root.addSystemIncludePath(sdk.path("include"));
        root.addLibraryPath(sdk.path("lib"));
    }
    library.addCSourceFile(.{ .file = b.path("src/sound_device.c"), .flags = &.{"-std=c99"} });
    root.linkLibrary(library);
    if (target.result.os.tag == .linux) {
        // Zig 0.14.1 otherwise puts the X11 shared libraries inside the static raylib archive.
        const links = &library.root_module.link_objects;
        var i: usize = 0;
        while (i < links.items.len) {
            if (links.items[i] == .system_lib) {
                root.link_objects.append(b.allocator, links.orderedRemove(i)) catch @panic("OOM");
            } else i += 1;
        }
    }
    const filters = b.option([]const []const u8, "test-filter", "Run only the tests whose names contain these strings") orelse &.{};
    const exe = addGame(b, root);
    b.installArtifact(exe);
    const run = b.addRunArtifact(exe);
    if (b.args) |args| run.addArgs(args);
    b.step("run", "Play Wanderer").dependOn(&run.step);
    const tests = b.addTest(.{ .root_module = root, .filters = filters });
    tests.stack_size = exe.stack_size;
    const test_step = b.step("test", "Run gameplay and engine tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const verify = b.step("verify", "Compile and install Wanderer and run its tests");
    verify.dependOn(b.getInstallStep());
    verify.dependOn(test_step);
    // Artifacts whose binary nothing asks for compile with -fno-emit-bin: analysis without LLVM.
    const check = b.step("check", "Type-check the game and tests");
    check.dependOn(&addGame(b, root).step);
    check.dependOn(&b.addTest(.{ .root_module = root, .filters = filters }).step);
}

fn addGame(b: *std.Build, root: *std.Build.Module) *std.Build.Step.Compile {
    const exe = b.addExecutable(.{ .name = "wanderer", .root_module = root });
    if (root.resolved_target.?.result.os.tag == .windows) exe.subsystem = .Windows;
    exe.stack_size = 512 * 1024 * 1024;
    return exe;
}

fn bundledWorlds(b: *std.Build, os: std.Target.Os.Tag) *std.Build.Module {
    const files = b.addWriteFiles();
    var names = std.ArrayList([]const u8).init(b.allocator);
    map_files.appendNames(b.build_root.handle, b.allocator, &names, std.math.maxInt(usize), os) catch |err| std.debug.panic("Reading {s}: {s}", .{ map_files.dir_name, @errorName(err) });
    for (names.items) |name| if (name.len > map_files.max_name) std.debug.panic("{s}: map names are at most {d} bytes", .{ name, map_files.max_name });
    std.mem.sort([]const u8, names.items, os, map_files.storedNameLess);
    var source = std.ArrayList(u8).init(b.allocator);
    source.appendSlice("const Map = struct { name: []const u8, text: []const u8 };\n") catch @panic("OOM");
    for ([_]bool{ false, true }) |fixtures| {
        source.appendSlice(if (fixtures) "pub const fixtures = &[_]Map{\n" else "pub const maps = &[_]Map{\n") catch @panic("OOM");
        for (names.items) |name| {
            if (map_files.isFixtureFor(os, name) != fixtures) continue;
            const escaped = std.zig.fmtEscapes(name);
            source.writer().print("    .{{ .name = \"{}\", .text = @embedFile(\"{}" ++ map_files.extension ++ "\") }},\n", .{ escaped, escaped }) catch @panic("OOM");
        }
        source.appendSlice("};\n") catch @panic("OOM");
    }
    for (names.items) |name| _ = files.addCopyFile(b.path(b.fmt(map_files.path_format, .{ map_files.directoryFor(os, name), name })), b.fmt(map_files.file_format, .{name}));
    return b.createModule(.{ .root_source_file = files.add("worlds.zig", source.items) });
}
