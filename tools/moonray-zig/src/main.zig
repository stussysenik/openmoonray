const std = @import("std");
const builtin = @import("builtin");
const cli = @import("cli.zig");
const runner = @import("runner.zig");
const toolchain = @import("toolchain.zig");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var parsed = cli.parse(allocator) catch |err| {
        cli.printUsageToStderr();
        return err;
    };
    defer parsed.deinit();

    switch (parsed.command) {
        .doctor => |options| try runDoctor(allocator, options),
        .init_example => |options| try runInitExample(options),
        .render => |options| try runner.runRender(allocator, options),
    }
}

fn runDoctor(allocator: std.mem.Allocator, options: cli.DoctorOptions) !void {
    const report = try toolchain.doctor(allocator, options.moonray_bin);
    defer allocator.free(report.help_snippet);
    defer allocator.free(report.moonray_path);
    defer if (report.source_root) |value| allocator.free(value);

    std.debug.print("platform: {s}-{s}\n", .{ report.platform, @tagName(builtin.cpu.arch) });
    std.debug.print("zig: {s}\n", .{report.zig_version});
    std.debug.print("moonray: {s}\n", .{report.moonray_path});
    std.debug.print("resolved_from: {s}\n", .{report.resolved_from});
    if (report.source_root) |value| {
        std.debug.print("source_root: {s}\n", .{value});
    }
    std.debug.print("help: {s}\n", .{report.help_snippet});
    if (options.verbose) {
        std.debug.print("status: upstream CLI responded to `moonray -h`\n", .{});
    }
}

fn runInitExample(options: cli.InitExampleOptions) !void {
    try std.fs.cwd().makePath(options.out_dir);
    const destination = try std.fs.path.join(std.heap.page_allocator, &.{ options.out_dir, "basic.mz.json" });
    defer std.heap.page_allocator.free(destination);

    if (!options.force) {
        if (std.fs.cwd().access(destination, .{})) |_| {
            return error.PathAlreadyExists;
        } else |_| {}
    }

    const file = try std.fs.cwd().createFile(destination, .{ .truncate = true });
    defer file.close();
    try file.writeAll(EXAMPLE_SCENE);
}

const EXAMPLE_SCENE =
    \\{
    \\  "version": 1,
    \\  "camera": {
    \\    "eye": [0.0, 1.5, 6.0],
    \\    "target": [0.0, 1.0, 0.0],
    \\    "up": [0.0, 1.0, 0.0],
    \\    "fov": 42.0
    \\  },
    \\  "image": {
    \\    "width": 960,
    \\    "height": 540
    \\  },
    \\  "render": {
    \\    "samples": 16,
    \\    "output": "renders/basic.exr"
    \\  },
    \\  "materials": [
    \\    {
    \\      "id": "mat_ground",
    \\      "type": "diffuse",
    \\      "albedo": [0.75, 0.78, 0.82]
    \\    },
    \\    {
    \\      "id": "mat_ball",
    \\      "type": "diffuse",
    \\      "albedo": [0.92, 0.35, 0.22]
    \\    }
    \\  ],
    \\  "primitives": [
    \\    {
    \\      "id": "ground",
    \\      "type": "plane",
    \\      "material": "mat_ground",
    \\      "center": [0.0, 0.0, 0.0],
    \\      "size": [12.0, 12.0],
    \\      "axis": "xz"
    \\    },
    \\    {
    \\      "id": "ball",
    \\      "type": "sphere",
    \\      "material": "mat_ball",
    \\      "center": [0.0, 1.0, 0.0],
    \\      "radius": 1.0
    \\    }
    \\  ],
    \\  "lights": [
    \\    {
    \\      "id": "sun_key",
    \\      "type": "distant",
    \\      "direction": [0.5, 1.0, 0.25],
    \\      "color": [1.0, 0.96, 0.9],
    \\      "intensity": 2.5,
    \\      "angular_extent": 0.53
    \\    }
    \\  ]
    \\}
;

test {
    _ = cli;
    _ = runner;
    _ = toolchain;
}
