const std = @import("std");
const builtin = @import("builtin");

pub const Error = error{
    BinaryNotFound,
    HealthCheckFailed,
};

pub const ToolchainConfig = struct {
    moonray_bin: []const u8,
    source_root: ?[]const u8 = null,
    resolved_from: ResolutionSource,

    pub fn deinit(self: *ToolchainConfig, allocator: std.mem.Allocator) void {
        allocator.free(self.moonray_bin);
        if (self.source_root) |value| allocator.free(value);
    }
};

pub const ResolutionSource = enum {
    cli_override,
    env_override,
    local_source_build,
    path,
};

pub const DoctorReport = struct {
    platform: []const u8,
    zig_version: []const u8,
    moonray_path: []const u8,
    help_snippet: []const u8,
    source_root: ?[]const u8 = null,
    resolved_from: []const u8,
};

pub fn resolve(allocator: std.mem.Allocator, moonray_override: ?[]const u8) !ToolchainConfig {
    if (moonray_override) |value| {
        const path = try ensureCandidatePath(allocator, value);
        return .{
            .moonray_bin = path,
            .resolved_from = .cli_override,
        };
    }

    const env_override = std.process.getEnvVarOwned(allocator, "OPENMOONRAY_BIN") catch null;
    if (env_override) |value| {
        defer allocator.free(value);
        const path = try ensureCandidatePath(allocator, value);
        return .{
            .moonray_bin = path,
            .resolved_from = .env_override,
        };
    }

    if (try findLocalWorkspaceRoot(allocator)) |source_root| {
        errdefer allocator.free(source_root);
        if (try findBuiltBinaryInRoot(allocator, source_root)) |binary_path| {
            return .{
                .moonray_bin = binary_path,
                .source_root = source_root,
                .resolved_from = .local_source_build,
            };
        }
        allocator.free(source_root);
    }

    const path_env = std.process.getEnvVarOwned(allocator, "PATH") catch null;
    defer if (path_env) |value| allocator.free(value);
    if (path_env) |value| {
        var it = std.mem.splitScalar(u8, value, std.fs.path.delimiter);
        while (it.next()) |entry| {
            if (entry.len == 0) continue;
            const candidate = try std.fs.path.join(allocator, &.{ entry, "moonray" });
            defer allocator.free(candidate);
            if (pathExists(candidate)) {
                return .{
                    .moonray_bin = try allocator.dupe(u8, candidate),
                    .resolved_from = .path,
                };
            }
        }
    }

    return Error.BinaryNotFound;
}

pub fn doctor(allocator: std.mem.Allocator, moonray_override: ?[]const u8) !DoctorReport {
    var toolchain = try resolve(allocator, moonray_override);
    errdefer toolchain.deinit(allocator);

    const argv = [_][]const u8{
        toolchain.moonray_bin,
        "-h",
    };
    const result = try std.process.Child.run(.{
        .allocator = allocator,
        .argv = &argv,
        .max_output_bytes = 32 * 1024,
    });
    defer allocator.free(result.stdout);
    defer allocator.free(result.stderr);

    const help_text = if (result.stdout.len != 0) result.stdout else result.stderr;
    const exited_ok = switch (result.term) {
        .Exited => |code| code == 0,
        else => false,
    };
    if (!exited_ok or std.mem.indexOf(u8, help_text, "Usage: moonray") == null) {
        return Error.HealthCheckFailed;
    }

    const snippet = try allocator.dupe(u8, firstLine(help_text));

    return .{
        .platform = @tagName(builtin.os.tag),
        .zig_version = builtin.zig_version_string,
        .moonray_path = toolchain.moonray_bin,
        .help_snippet = snippet,
        .source_root = toolchain.source_root,
        .resolved_from = @tagName(toolchain.resolved_from),
    };
}

fn ensureCandidatePath(allocator: std.mem.Allocator, value: []const u8) ![]const u8 {
    if (std.fs.path.isAbsolute(value)) {
        if (!pathExists(value)) return Error.BinaryNotFound;
        return try allocator.dupe(u8, value);
    }

    const candidate = try std.fs.path.join(allocator, &.{ ".", value });
    defer allocator.free(candidate);
    if (pathExists(candidate)) {
        return try allocator.dupe(u8, candidate);
    }

    return Error.BinaryNotFound;
}

fn pathExists(path: []const u8) bool {
    if (std.fs.path.isAbsolute(path)) {
        std.fs.accessAbsolute(path, .{}) catch return false;
        return true;
    }
    std.fs.cwd().access(path, .{}) catch return false;
    return true;
}

fn firstLine(text: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, text, '\n')) |index| {
        return text[0..index];
    }
    return text;
}

fn findLocalWorkspaceRoot(allocator: std.mem.Allocator) !?[]const u8 {
    const cwd = try std.process.getCwdAlloc(allocator);
    defer allocator.free(cwd);

    if (looksLikeOpenMoonrayRoot(cwd)) {
        return try allocator.dupe(u8, cwd);
    }

    const parent = std.fs.path.dirname(cwd);
    if (parent) |path| {
        if (looksLikeOpenMoonrayRoot(path)) {
            return try allocator.dupe(u8, path);
        }
    }

    const grandparent = if (parent) |value| std.fs.path.dirname(value) else null;
    if (grandparent) |path| {
        if (looksLikeOpenMoonrayRoot(path)) {
            return try allocator.dupe(u8, path);
        }
    }

    const nested = try std.fs.path.join(allocator, &.{ cwd, "upstream-openmoonray" });
    defer allocator.free(nested);
    if (looksLikeOpenMoonrayRoot(nested)) {
        return try allocator.dupe(u8, nested);
    }

    if (parent) |path| {
        const sibling = try std.fs.path.join(allocator, &.{ path, "upstream-openmoonray" });
        defer allocator.free(sibling);
        if (looksLikeOpenMoonrayRoot(sibling)) {
            return try allocator.dupe(u8, sibling);
        }
    }

    return null;
}

fn findBuiltBinaryInRoot(allocator: std.mem.Allocator, source_root: []const u8) !?[]const u8 {
    const candidates = [_][]const u8{
        "release/bin/moonray",
        "build/bin/moonray",
        "build/moonray",
        "cmake-build-release/bin/moonray",
        "cmake-build-debug/bin/moonray",
        "out/bin/moonray",
    };

    for (candidates) |rel_path| {
        const candidate = try std.fs.path.join(allocator, &.{ source_root, rel_path });
        defer allocator.free(candidate);
        if (pathExists(candidate)) {
            return try allocator.dupe(u8, candidate);
        }
    }

    return null;
}

fn looksLikeOpenMoonrayRoot(path: []const u8) bool {
    const required = [_][]const u8{
        "CMakeLists.txt",
        ".gitmodules",
        "moonray",
        "arras",
    };

    for (required) |rel_path| {
        const candidate = std.fs.path.join(std.heap.page_allocator, &.{ path, rel_path }) catch return false;
        defer std.heap.page_allocator.free(candidate);
        if (!pathExists(candidate)) return false;
    }

    return true;
}

test "resolve absolute override" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(.{ .sub_path = "moonray", .data = "fake" });
    const relative = try std.fs.path.join(std.testing.allocator, &.{ ".zig-cache", "tmp", &tmp.sub_path, "moonray" });
    defer std.testing.allocator.free(relative);

    const absolute = try std.fs.realpathAlloc(std.testing.allocator, relative);
    defer std.testing.allocator.free(absolute);

    var resolved = try resolve(std.testing.allocator, absolute);
    defer resolved.deinit(std.testing.allocator);
    try std.testing.expectEqualStrings(absolute, resolved.moonray_bin);
    try std.testing.expectEqual(ResolutionSource.cli_override, resolved.resolved_from);
}

test "find built binary in source root" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.makePath("release/bin");
    try tmp.dir.writeFile(.{ .sub_path = "release/bin/moonray", .data = "fake" });

    const relative_root = try std.fs.path.join(std.testing.allocator, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    defer std.testing.allocator.free(relative_root);

    const absolute_root = try std.fs.realpathAlloc(std.testing.allocator, relative_root);
    defer std.testing.allocator.free(absolute_root);

    const binary = (try findBuiltBinaryInRoot(std.testing.allocator, absolute_root)).?;
    defer std.testing.allocator.free(binary);

    try std.testing.expect(std.mem.endsWith(u8, binary, "release/bin/moonray"));
}
