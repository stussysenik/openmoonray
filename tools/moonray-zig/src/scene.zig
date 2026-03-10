const std = @import("std");

pub const Vec2 = [2]f64;
pub const Vec3 = [3]f64;

pub const MaterialType = enum {
    diffuse,
};

pub const PrimitiveType = enum {
    sphere,
    plane,
};

pub const PlaneAxis = enum {
    xy,
    xz,
    yz,
};

pub const LightType = enum {
    distant,
};

pub const Camera = struct {
    eye: Vec3,
    target: Vec3,
    up: Vec3,
    fov: f64,
};

pub const ImageSettings = struct {
    width: u32,
    height: u32,
};

pub const RenderSettings = struct {
    samples: u32,
    output: ?[]const u8 = null,
};

pub const Material = struct {
    id: []const u8,
    type: MaterialType,
    albedo: Vec3,
};

pub const Primitive = struct {
    id: []const u8,
    type: PrimitiveType,
    material: []const u8,
    center: Vec3,
    radius: ?f64 = null,
    size: ?Vec2 = null,
    axis: PlaneAxis = .xz,
};

pub const Light = struct {
    id: []const u8,
    type: LightType,
    direction: Vec3,
    color: Vec3 = .{ 1.0, 1.0, 1.0 },
    intensity: f64 = 1.0,
    angular_extent: f64 = 0.53,
};

pub const SceneFile = struct {
    version: u32,
    camera: Camera,
    image: ImageSettings,
    render: RenderSettings,
    materials: []const Material,
    primitives: []const Primitive,
    lights: []const Light = &.{},
};

pub const LoadedScene = struct {
    arena: std.heap.ArenaAllocator,
    data: SceneFile,
    path_abs: []const u8,

    pub fn deinit(self: *LoadedScene) void {
        self.arena.deinit();
    }
};

pub const Error = error{
    UnsupportedVersion,
    EmptyMaterials,
    EmptyPrimitives,
    InvalidCamera,
    InvalidImage,
    InvalidRender,
    InvalidMaterial,
    InvalidPrimitive,
    InvalidLight,
    DuplicateMaterialId,
    DuplicatePrimitiveId,
    DuplicateLightId,
    UnknownMaterialReference,
};

pub fn loadFromFile(allocator: std.mem.Allocator, path: []const u8) !LoadedScene {
    const path_abs = try std.fs.realpathAlloc(allocator, path);
    errdefer allocator.free(path_abs);

    var arena = std.heap.ArenaAllocator.init(allocator);
    errdefer arena.deinit();
    const arena_allocator = arena.allocator();

    const file = try std.fs.openFileAbsolute(path_abs, .{});
    defer file.close();

    const contents = try file.readToEndAlloc(arena_allocator, 2 * 1024 * 1024);
    const parsed = try std.json.parseFromSliceLeaky(SceneFile, arena_allocator, contents, .{
        .ignore_unknown_fields = false,
    });

    try validate(parsed);

    return .{
        .arena = arena,
        .data = parsed,
        .path_abs = path_abs,
    };
}

pub fn validate(data: SceneFile) !void {
    if (data.version != 1) return Error.UnsupportedVersion;
    if (data.materials.len == 0) return Error.EmptyMaterials;
    if (data.primitives.len == 0) return Error.EmptyPrimitives;
    if (data.image.width == 0 or data.image.height == 0) return Error.InvalidImage;
    if (data.render.samples == 0) return Error.InvalidRender;

    try validateCamera(data.camera);
    try validateMaterials(data.materials);
    try validatePrimitives(data);
    try validateLights(data.lights);
}

fn validateCamera(camera: Camera) !void {
    if (camera.fov <= 1.0 or camera.fov >= 179.0) return Error.InvalidCamera;
    if (vec3ApproxEq(camera.eye, camera.target)) return Error.InvalidCamera;
    if (vectorLength(camera.up) <= 0.000001) return Error.InvalidCamera;
}

fn validateMaterials(materials: []const Material) !void {
    for (materials, 0..) |material, index| {
        if (material.id.len == 0) return Error.InvalidMaterial;
        if (!isColorValid(material.albedo)) return Error.InvalidMaterial;
        for (materials[(index + 1)..]) |other| {
            if (std.mem.eql(u8, material.id, other.id)) {
                return Error.DuplicateMaterialId;
            }
        }
    }
}

fn validatePrimitives(data: SceneFile) !void {
    for (data.primitives, 0..) |primitive, index| {
        if (primitive.id.len == 0) return Error.InvalidPrimitive;
        if (!hasMaterial(data.materials, primitive.material)) return Error.UnknownMaterialReference;

        switch (primitive.type) {
            .sphere => {
                if (primitive.radius == null or primitive.radius.? <= 0.0) {
                    return Error.InvalidPrimitive;
                }
            },
            .plane => {
                if (primitive.size == null) return Error.InvalidPrimitive;
                const size = primitive.size.?;
                if (size[0] <= 0.0 or size[1] <= 0.0) return Error.InvalidPrimitive;
            },
        }

        for (data.primitives[(index + 1)..]) |other| {
            if (std.mem.eql(u8, primitive.id, other.id)) {
                return Error.DuplicatePrimitiveId;
            }
        }
    }
}

fn validateLights(lights: []const Light) !void {
    for (lights, 0..) |light, index| {
        if (light.id.len == 0) return Error.InvalidLight;
        if (vectorLength(light.direction) <= 0.000001) return Error.InvalidLight;
        if (!isColorValid(light.color)) return Error.InvalidLight;
        if (light.intensity <= 0.0 or light.angular_extent <= 0.0) return Error.InvalidLight;

        for (lights[(index + 1)..]) |other| {
            if (std.mem.eql(u8, light.id, other.id)) {
                return Error.DuplicateLightId;
            }
        }
    }
}

fn hasMaterial(materials: []const Material, id: []const u8) bool {
    for (materials) |material| {
        if (std.mem.eql(u8, material.id, id)) return true;
    }
    return false;
}

fn isColorValid(color: Vec3) bool {
    return color[0] >= 0.0 and color[1] >= 0.0 and color[2] >= 0.0;
}

fn vectorLength(vec: Vec3) f64 {
    return @sqrt(vec[0] * vec[0] + vec[1] * vec[1] + vec[2] * vec[2]);
}

fn vec3ApproxEq(a: Vec3, b: Vec3) bool {
    return std.math.approxEqAbs(f64, a[0], b[0], 0.000001) and
        std.math.approxEqAbs(f64, a[1], b[1], 0.000001) and
        std.math.approxEqAbs(f64, a[2], b[2], 0.000001);
}

test "load example scene" {
    const example = @embedFile("../examples/basic.mz.json");

    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const parsed = try std.json.parseFromSliceLeaky(SceneFile, arena.allocator(), example, .{
        .ignore_unknown_fields = false,
    });
    try validate(parsed);
    try std.testing.expectEqual(@as(u32, 1), parsed.version);
    try std.testing.expectEqual(@as(usize, 2), parsed.primitives.len);
}
