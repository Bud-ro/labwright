const std = @import("std");
const builtin = @import("builtin");
const Dependency = struct { url: []const u8, hash: []const u8 };
const manifest: struct {
    name: @TypeOf(.labwright_rsrc),
    version: []const u8,
    dependencies: struct { libdeflate: Dependency },
    fingerprint: u64,
    minimum_zig_version: []const u8,
    paths: []const []const u8,
} = @import("build.zig.zon");

comptime {
    const required = std.SemanticVersion.parse(manifest.minimum_zig_version) catch @compileError("build.zig.zon states no valid minimum_zig_version");
    if (builtin.zig_version.order(required) == .lt) @compileError("labwright_rsrc builds with Zig " ++ manifest.minimum_zig_version ++ ", the version build.zig.zon pins; this is Zig " ++ builtin.zig_version_string);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    _ = configure(b, b.addModule("labwright_rsrc", .{ .root_source_file = b.path("src/lib.zig"), .target = target, .optimize = optimize, .link_libc = true, .pic = true }));
    const static = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .static, .root_module = library(b, target, optimize) });
    const shared = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .dynamic, .root_module = library(b, target, optimize) });
    static.bundle_compiler_rt = true;
    static.bundle_ubsan_rt = true;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("exports.map"));
    b.installArtifact(static);
    b.installArtifact(shared);
    b.installFile(header_path, "include/labwright_rsrc.h");
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(b.dependency("libdeflate", .{}).path("libdeflate.h"), .header, "libdeflate.h").step);
    const describe = b.addLibrary(.{ .name = "labwright_rsrc_describe", .linkage = .static, .root_module = b.createModule(.{ .root_source_file = b.path("../conformance/describe.zig"), .target = target, .optimize = optimize, .pic = true, .imports = &.{.{ .name = "schema", .module = schemaModule(b, target, optimize) }} }) });
    b.installArtifact(describe);
    const laws_optimize = b.option(std.builtin.OptimizeMode, "laws-optimize", "How the corpus laws and the library under them are compiled (default fast)") orelse .fast;
    const laws_module = b.createModule(.{ .root_source_file = b.path("corpus_test/main.zig"), .target = target, .optimize = laws_optimize, .link_libc = true });
    laws_module.addImport("labwright_rsrc", library(b, target, laws_optimize));
    const laws = b.addExecutable(.{ .name = "laws", .root_module = laws_module });
    const run_laws = b.addRunArtifact(laws);
    run_laws.addPassthruArgs();
    b.step("laws", "Hold a directory of files to the corpus laws: zig build laws -- CORPUS_DIR").dependOn(&run_laws.step);
    b.step("laws-exe", "Build the corpus laws alone").dependOn(&b.addInstallArtifact(laws, .{}).step);
    const unit_module = b.createModule(.{ .root_source_file = b.path("test/tests.zig"), .target = target, .optimize = optimize, .link_libc = true });
    unit_module.addImport("labwright_rsrc", library(b, target, optimize));
    const api = b.addExecutable(.{ .name = "api", .root_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true }) });
    api.root_module.addCSourceFile(.{ .file = b.path("../conformance/api.c"), .flags = &c_flags });
    api.root_module.addIncludePath(b.path("../include"));
    api.root_module.addIncludePath(b.path("../conformance"));
    api.root_module.addIncludePath(b.dependency("libdeflate", .{}).path("."));
    api.root_module.linkLibrary(static);
    api.root_module.linkLibrary(describe);
    const test_step = b.step("test", "Run the unit tests, the C API tests and the checks that the generated header and description are current");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = library(b, target, optimize) })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_module })).step);
    test_step.dependOn(&b.addRunArtifact(api).step);
    const api_tool = apiGenerator(b);
    const update = b.addUpdateSourceFiles();
    for ([_][2][]const u8{ .{ "header", header_path }, .{ "json", description }, .{ "catalog", catalog } }) |out| {
        const check = b.addRunArtifact(api_tool);
        check.addFileArg(b.path(api_source));
        check.addArg(out[0]);
        check.addFileArg(b.path(out[1]));
        test_step.dependOn(&check.step);
        const run = b.addRunArtifact(api_tool);
        run.addFileArg(b.path(api_source));
        run.addArg(out[0]);
        update.addCopyFileToSource(run.captureStdOut(.{ .basename = std.fs.path.basename(out[1]) }), out[1]);
    }
    b.step("gen", "Regenerate " ++ header_path ++ ", " ++ description ++ " and " ++ catalog ++ " from " ++ api_source ++ " and the catalog sources").dependOn(&update.step);
}

const api_source = "api/labwright_rsrc.zig";
const header_path = "../include/labwright_rsrc.h";
const description = "../description/labwright_rsrc.json";
const catalog = "../description/labwright_rsrc_catalog.json";

fn apiGenerator(b: *std.Build) *std.Build.Step.Compile {
    const tool = b.createModule(.{ .root_source_file = b.path("tool/gen_api.zig"), .target = b.graph.host, .optimize = .Debug });
    const api = b.createModule(.{ .root_source_file = b.path(api_source) });
    tool.addImport("api", api);
    const pool = b.createModule(.{ .root_source_file = b.path("src/catalogue_pool.zig"), .target = b.graph.host, .optimize = .Debug });
    pool.addImport("api", api);
    tool.addImport("catalog", pool);
    return b.addExecutable(.{ .name = "gen_api", .root_module = tool });
}

fn schemaModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const m = b.createModule(.{ .root_source_file = b.path("src/schema.zig"), .target = target, .optimize = optimize });
    m.addImport("api", b.createModule(.{ .root_source_file = b.path(api_source) }));
    return m;
}

const c_flags = [_][]const u8{ "-std=c23", "-Wall", "-Wextra", "-Werror" };

fn library(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return configure(b, b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .link_libc = true, .pic = true }));
}

fn configure(b: *std.Build, module: *std.Build.Module) *std.Build.Module {
    module.addImport("api", b.createModule(.{ .root_source_file = b.path(api_source) }));
    module.addCSourceFiles(.{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_compress.c", "deflate_decompress.c", "zlib_compress.c", "zlib_decompress.c", "adler32.c", "crc32.c", "utils.c", "x86/cpu_features.c", "arm/cpu_features.c" },
        .flags = &.{"-fvisibility=hidden"},
    });
    return module;
}
