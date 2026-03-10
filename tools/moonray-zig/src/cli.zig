const std = @import("std");

pub const Error = error{InvalidArguments};

pub const DoctorOptions = struct {
    moonray_bin: ?[]const u8 = null,
    verbose: bool = false,
};

pub const InitExampleOptions = struct {
    out_dir: []const u8,
    force: bool = false,
};

pub const RenderOptions = struct {
    scene_path: []const u8,
    out_path: ?[]const u8 = null,
    width: ?u32 = null,
    height: ?u32 = null,
    samples: ?u32 = null,
    moonray_bin: ?[]const u8 = null,
    work_dir: ?[]const u8 = null,
    keep_rdla: bool = false,
    verbose: bool = false,
};

pub const Command = union(enum) {
    doctor: DoctorOptions,
    init_example: InitExampleOptions,
    render: RenderOptions,
};

pub const ParsedCommand = struct {
    command: Command,
    args: []const [:0]u8,
    allocator: std.mem.Allocator,

    pub fn deinit(self: *ParsedCommand) void {
        std.process.argsFree(self.allocator, self.args);
    }
};

pub fn parse(allocator: std.mem.Allocator) !ParsedCommand {
    const args = try std.process.argsAlloc(allocator);
    errdefer std.process.argsFree(allocator, args);

    if (args.len < 2) {
        return Error.InvalidArguments;
    }

    const subcommand = args[1];

    if (std.mem.eql(u8, subcommand, "doctor")) {
        var options = DoctorOptions{};
        var i: usize = 2;
        while (i < args.len) : (i += 1) {
            const arg = args[i];
            if (std.mem.eql(u8, arg, "--moonray-bin")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.moonray_bin = args[i];
            } else if (std.mem.eql(u8, arg, "--verbose")) {
                options.verbose = true;
            } else {
                return Error.InvalidArguments;
            }
        }
        return .{ .command = .{ .doctor = options }, .args = args, .allocator = allocator };
    }

    if (std.mem.eql(u8, subcommand, "init-example")) {
        if (args.len < 3) return Error.InvalidArguments;
        var options = InitExampleOptions{
            .out_dir = args[2],
        };

        var i: usize = 3;
        while (i < args.len) : (i += 1) {
            const arg = args[i];
            if (std.mem.eql(u8, arg, "--force")) {
                options.force = true;
            } else {
                return Error.InvalidArguments;
            }
        }

        return .{ .command = .{ .init_example = options }, .args = args, .allocator = allocator };
    }

    if (std.mem.eql(u8, subcommand, "render")) {
        if (args.len < 3) return Error.InvalidArguments;
        var options = RenderOptions{
            .scene_path = args[2],
        };

        var i: usize = 3;
        while (i < args.len) : (i += 1) {
            const arg = args[i];
            if (std.mem.eql(u8, arg, "--out")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.out_path = args[i];
            } else if (std.mem.eql(u8, arg, "--width")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.width = try parseU32(args[i]);
            } else if (std.mem.eql(u8, arg, "--height")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.height = try parseU32(args[i]);
            } else if (std.mem.eql(u8, arg, "--samples")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.samples = try parseU32(args[i]);
            } else if (std.mem.eql(u8, arg, "--moonray-bin")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.moonray_bin = args[i];
            } else if (std.mem.eql(u8, arg, "--work-dir")) {
                i += 1;
                if (i >= args.len) return Error.InvalidArguments;
                options.work_dir = args[i];
            } else if (std.mem.eql(u8, arg, "--keep-rdla")) {
                options.keep_rdla = true;
            } else if (std.mem.eql(u8, arg, "--verbose")) {
                options.verbose = true;
            } else {
                return Error.InvalidArguments;
            }
        }

        return .{ .command = .{ .render = options }, .args = args, .allocator = allocator };
    }

    return Error.InvalidArguments;
}

pub fn printUsage(writer: anytype) !void {
    try writer.writeAll(
        \\Usage:
        \\  moonray-zig doctor [--moonray-bin <path>] [--verbose]
        \\  moonray-zig init-example <dir> [--force]
        \\  moonray-zig render <scene.mz.json> [--out <path>] [--width <int>] [--height <int>] [--samples <int>]
        \\      [--moonray-bin <path>] [--work-dir <path>] [--keep-rdla] [--verbose]
        \\
        \\Commands:
        \\  doctor        Validate the upstream moonray binary with `moonray -h`.
        \\  init-example  Write a runnable starter scene file into the target directory.
        \\  render        Validate, translate, and dispatch a scene to the moonray CLI.
        \\
    );
}

pub fn printUsageToStderr() void {
    std.debug.print(
        \\Usage:
        \\  moonray-zig doctor [--moonray-bin <path>] [--verbose]
        \\  moonray-zig init-example <dir> [--force]
        \\  moonray-zig render <scene.mz.json> [--out <path>] [--width <int>] [--height <int>] [--samples <int>]
        \\      [--moonray-bin <path>] [--work-dir <path>] [--keep-rdla] [--verbose]
        \\
        \\Commands:
        \\  doctor        Validate the upstream moonray binary with `moonray -h`.
        \\  init-example  Write a runnable starter scene file into the target directory.
        \\  render        Validate, translate, and dispatch a scene to the moonray CLI.
        \\
    , .{});
}

fn parseU32(value: []const u8) !u32 {
    return std.fmt.parseInt(u32, value, 10) catch Error.InvalidArguments;
}

test "usage prints" {
    var list = std.array_list.Managed(u8).init(std.testing.allocator);
    defer list.deinit();
    try printUsage(list.writer());
    try std.testing.expect(list.items.len != 0);
}
