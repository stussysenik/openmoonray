const std = @import("std");
const cli = @import("cli.zig");
const scene = @import("scene.zig");

pub const RenderRequest = struct {
    scene_path_abs: []const u8,
    scene_dir_abs: []const u8,
    output_path_abs: []const u8,
    work_dir_abs: []const u8,
    width: u32,
    height: u32,
    samples: u32,
    keep_rdla: bool,
    verbose: bool,
    moonray_bin_override: ?[]const u8,

    pub fn deinit(self: *RenderRequest, allocator: std.mem.Allocator) void {
        allocator.free(self.scene_path_abs);
        allocator.free(self.scene_dir_abs);
        allocator.free(self.output_path_abs);
        allocator.free(self.work_dir_abs);
    }
};

pub fn resolveRenderRequest(
    allocator: std.mem.Allocator,
    options: cli.RenderOptions,
    loaded_scene: *const scene.LoadedScene,
) !RenderRequest {
    const scene_path_abs = try std.fs.realpathAlloc(allocator, options.scene_path);
    errdefer allocator.free(scene_path_abs);

    const scene_dir_abs = try parentDirAlloc(allocator, scene_path_abs);
    errdefer allocator.free(scene_dir_abs);

    const output_path_abs = try resolveOutputPath(allocator, options, loaded_scene, scene_dir_abs);
    errdefer allocator.free(output_path_abs);

    const work_dir_abs = try resolveWorkDir(allocator, options, scene_path_abs);
    errdefer allocator.free(work_dir_abs);

    return .{
        .scene_path_abs = scene_path_abs,
        .scene_dir_abs = scene_dir_abs,
        .output_path_abs = output_path_abs,
        .work_dir_abs = work_dir_abs,
        .width = options.width orelse loaded_scene.data.image.width,
        .height = options.height orelse loaded_scene.data.image.height,
        .samples = options.samples orelse loaded_scene.data.render.samples,
        .keep_rdla = options.keep_rdla,
        .verbose = options.verbose,
        .moonray_bin_override = options.moonray_bin,
    };
}

pub fn resolveOutputPath(
    allocator: std.mem.Allocator,
    options: cli.RenderOptions,
    loaded_scene: *const scene.LoadedScene,
    scene_dir_abs: []const u8,
) ![]const u8 {
    if (options.out_path) |out_path| {
        return absolutizeFrom(allocator, out_path, null);
    }

    if (loaded_scene.data.render.output) |scene_output| {
        return absolutizeFrom(allocator, scene_output, scene_dir_abs);
    }

    const basename = std.fs.path.basename(loaded_scene.path_abs);
    const stem = stripSceneSuffix(basename);
    const file_name = try std.fmt.allocPrint(allocator, "{s}.exr", .{stem});
    defer allocator.free(file_name);
    const joined = try std.fs.path.join(allocator, &.{ scene_dir_abs, file_name });
    return joined;
}

fn resolveWorkDir(
    allocator: std.mem.Allocator,
    options: cli.RenderOptions,
    scene_path_abs: []const u8,
) ![]const u8 {
    if (options.work_dir) |work_dir| {
        return absolutizeFrom(allocator, work_dir, null);
    }

    const tmp_root = std.process.getEnvVarOwned(allocator, "TMPDIR") catch try allocator.dupe(u8, "/tmp");
    defer allocator.free(tmp_root);

    const stem = stripSceneSuffix(std.fs.path.basename(scene_path_abs));
    return try std.fs.path.join(allocator, &.{ tmp_root, "moonray-zig", stem });
}

pub fn stripSceneSuffix(file_name: []const u8) []const u8 {
    if (std.mem.endsWith(u8, file_name, ".mz.json")) {
        return file_name[0 .. file_name.len - ".mz.json".len];
    }
    if (std.mem.endsWith(u8, file_name, ".json")) {
        return file_name[0 .. file_name.len - ".json".len];
    }
    if (std.mem.endsWith(u8, file_name, ".rdla")) {
        return file_name[0 .. file_name.len - ".rdla".len];
    }
    return std.fs.path.stem(file_name);
}

fn absolutizeFrom(allocator: std.mem.Allocator, path: []const u8, base_dir: ?[]const u8) ![]const u8 {
    if (std.fs.path.isAbsolute(path)) {
        return try allocator.dupe(u8, path);
    }

    var owned_base: ?[]u8 = null;
    defer if (owned_base) |value| allocator.free(value);

    const base = if (base_dir) |value| value else blk: {
        owned_base = try std.process.getCwdAlloc(allocator);
        break :blk owned_base.?;
    };
    return try std.fs.path.join(allocator, &.{ base, path });
}

fn parentDirAlloc(allocator: std.mem.Allocator, path: []const u8) ![]const u8 {
    const parent = std.fs.path.dirname(path) orelse ".";
    return try allocator.dupe(u8, parent);
}

test "strip scene suffix" {
    try std.testing.expectEqualStrings("example", stripSceneSuffix("example.mz.json"));
    try std.testing.expectEqualStrings("example", stripSceneSuffix("example.json"));
    try std.testing.expectEqualStrings("example", stripSceneSuffix("example.rdla"));
}
