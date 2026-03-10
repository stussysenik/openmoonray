const std = @import("std");
const config = @import("config.zig");
const rdla_emit = @import("rdla_emit.zig");
const scene = @import("scene.zig");
const toolchain = @import("toolchain.zig");

pub fn runRender(
    allocator: std.mem.Allocator,
    options: @import("cli.zig").RenderOptions,
) !void {
    var loaded_scene = try scene.loadFromFile(allocator, options.scene_path);
    defer loaded_scene.deinit();
    defer allocator.free(loaded_scene.path_abs);

    var request = try config.resolveRenderRequest(allocator, options, &loaded_scene);
    defer request.deinit(allocator);

    var tc = try toolchain.resolve(allocator, request.moonray_bin_override);
    defer tc.deinit(allocator);

    try std.fs.cwd().makePath(request.work_dir_abs);
    const rdla_name = try std.fmt.allocPrint(allocator, "{s}.rdla", .{config.stripSceneSuffix(std.fs.path.basename(request.scene_path_abs))});
    defer allocator.free(rdla_name);
    const rdla_path = try std.fs.path.join(allocator, &.{ request.work_dir_abs, rdla_name });
    defer allocator.free(rdla_path);

    const rdla = try rdla_emit.emit(allocator, &request, &loaded_scene.data);
    defer allocator.free(rdla);

    try writeAbsoluteFile(rdla_path, rdla);
    if (request.verbose) {
        std.debug.print("Wrote {s}\n", .{rdla_path});
    }

    const output_dir = std.fs.path.dirname(request.output_path_abs) orelse ".";
    try std.fs.cwd().makePath(output_dir);

    var argv_list = std.array_list.Managed([]const u8).init(allocator);
    defer argv_list.deinit();
    try argv_list.append(tc.moonray_bin);
    try argv_list.append("-in");
    try argv_list.append(rdla_path);
    try argv_list.append("-out");
    try argv_list.append(request.output_path_abs);
    try argv_list.append("-exec_mode");
    try argv_list.append("scalar");
    if (request.verbose) {
        try argv_list.append("-info");
    }

    var child = std.process.Child.init(argv_list.items, allocator);
    child.stdin_behavior = .Ignore;
    child.stdout_behavior = .Inherit;
    child.stderr_behavior = .Inherit;

    const term = try child.spawnAndWait();
    const exited_ok = switch (term) {
        .Exited => |code| code == 0,
        else => false,
    };
    if (!exited_ok) return error.RenderFailed;

    try std.fs.accessAbsolute(request.output_path_abs, .{});

    if (!request.keep_rdla) {
        std.fs.deleteFileAbsolute(rdla_path) catch {};
    }
}

fn writeAbsoluteFile(path: []const u8, contents: []const u8) !void {
    const file = try std.fs.createFileAbsolute(path, .{ .truncate = true });
    defer file.close();
    try file.writeAll(contents);
}
