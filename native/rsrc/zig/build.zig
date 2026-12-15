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
    const types = b.createModule(.{ .root_source_file = b.path(generated) });
    types.addImport("refs", b.createModule(.{ .root_source_file = b.path("src/refs.zig") }));
    _ = configure(b, b.addModule("labwright_rsrc", .{ .root_source_file = b.path("src/lib.zig"), .target = target, .optimize = optimize, .link_libc = true, .pic = true }), types, target, optimize);
    const static = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .static, .root_module = library(b, types, target, optimize) });
    const shared = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .dynamic, .root_module = library(b, types, target, optimize) });
    static.bundle_compiler_rt = true;
    static.bundle_ubsan_rt = true;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("exports.map"));
    b.installArtifact(static);
    b.installArtifact(shared);
    b.installFile("../include/labwright_rsrc.h", "include/labwright_rsrc.h");
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(b.dependency("libdeflate", .{}).path("libdeflate.h"), .header, "libdeflate.h").step);
    const laws_optimize = b.option(std.builtin.OptimizeMode, "laws-optimize", "How the corpus laws and the library under them are compiled (default fast)") orelse .fast;
    const laws_module = b.createModule(.{ .root_source_file = b.path("src/laws/main.zig"), .target = target, .optimize = laws_optimize, .link_libc = true });
    const laws_library = library(b, types, target, laws_optimize);
    laws_module.addImport("labwright_rsrc", laws_library);
    laws_module.addImport("c", laws_library.import_table.get("c").?);
    const laws = b.addExecutable(.{ .name = "laws", .root_module = laws_module });
    const run_laws = b.addRunArtifact(laws);
    run_laws.addPassthruArgs();
    b.step("laws", "Hold a directory of files to the corpus laws: zig build laws -- CORPUS_DIR").dependOn(&run_laws.step);
    b.step("laws-exe", "Build the corpus laws alone").dependOn(&b.addInstallArtifact(laws, .{}).step);
    const tests = b.addTest(.{ .root_module = library(b, types, target, optimize) });
    const api = b.addExecutable(.{ .name = "api", .root_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true }) });
    api.root_module.addCSourceFile(.{ .file = b.path("../conformance/api.c"), .flags = &c_flags });
    api.root_module.addIncludePath(b.path("../include"));
    api.root_module.addIncludePath(b.dependency("libdeflate", .{}).path("."));
    api.root_module.linkLibrary(static);
    const test_step = b.step("test", "Run the unit tests, the C API tests and the check that the generated rows are current");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    test_step.dependOn(&b.addRunArtifact(api).step);
    const docs_tool = docsGenerator(b);
    const docs_check = b.addRunArtifact(docs_tool);
    docs_check.addFileArg(b.path(header_path));
    docs_check.addFileArg(b.path(docs));
    test_step.dependOn(&docs_check.step);
    const gen_tool = generator(b);
    const check = b.addRunArtifact(gen_tool);
    check.addFileArg(b.path(generated));
    test_step.dependOn(&check.step);
    const docs_run = b.addRunArtifact(docs_tool);
    docs_run.addFileArg(b.path(header_path));
    const docs_update = b.addUpdateSourceFiles();
    docs_update.addCopyFileToSource(docs_run.captureStdOut(.{ .basename = "labwright_rsrc_docs.h" }), docs);
    const gen_after_docs = generator(b);
    gen_after_docs.step.dependOn(&docs_update.step);
    const update = b.addUpdateSourceFiles();
    update.addCopyFileToSource(b.addRunArtifact(gen_after_docs).captureStdOut(.{ .basename = "lw_types.zig" }), generated);
    const api_tool = apiGenerator(b);
    const description_check = b.addRunArtifact(api_tool);
    description_check.addFileArg(b.path(api_source));
    description_check.addArg("json");
    description_check.addFileArg(b.path(description));
    test_step.dependOn(&description_check.step);
    const description_run = b.addRunArtifact(api_tool);
    description_run.addFileArg(b.path(api_source));
    description_run.addArg("json");
    update.addCopyFileToSource(description_run.captureStdOut(.{ .basename = "labwright_rsrc.json" }), description);
    b.step("gen", "Regenerate " ++ docs ++ " from the header's comments, then " ++ generated ++ " from lw_describe and LW_T_ENUM_VALUE, and " ++ description ++ " from " ++ api_source).dependOn(&update.step);
}

const api_source = "api/labwright_rsrc.zig";
const description = "../description/labwright_rsrc.json";

fn apiGenerator(b: *std.Build) *std.Build.Step.Compile {
    const tool = b.createModule(.{ .root_source_file = b.path("tool/gen_api.zig"), .target = b.graph.host, .optimize = .Debug });
    tool.addImport("api", b.createModule(.{ .root_source_file = b.path(api_source) }));
    return b.addExecutable(.{ .name = "gen_api", .root_module = tool });
}

const header_path = "../include/labwright_rsrc.h";
const docs = "../schema/labwright_rsrc_docs.h";

fn docsGenerator(b: *std.Build) *std.Build.Step.Compile {
    return b.addExecutable(.{ .name = "gen_docs", .root_module = b.createModule(.{ .root_source_file = b.path("tool/gen_docs.zig"), .target = b.graph.host, .optimize = .Debug }) });
}

const c_flags = [_][]const u8{ "-std=c23", "-Wall", "-Wextra", "-Werror" };

fn library(b: *std.Build, types: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return configure(b, b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize, .link_libc = true, .pic = true }), types, target, optimize);
}

fn header(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    return b.addTranslateC(.{ .root_source_file = b.path("../include/labwright_rsrc.h"), .target = target, .optimize = optimize }).createModule();
}

const generated = "src/generated/lw_types.zig";

fn generator(b: *std.Build) *std.Build.Step.Compile {
    const gen = b.createModule(.{ .root_source_file = b.path("tool/gen_types.zig"), .target = b.graph.host, .optimize = .Debug, .link_libc = true });
    gen.addIncludePath(b.path("../include"));
    gen.addImport("c", header(b, b.graph.host, .Debug));
    gen.addCSourceFile(.{ .file = b.path("../schema/labwright_rsrc_schema.c"), .flags = &c_flags });
    return b.addExecutable(.{ .name = "gen_types", .root_module = gen });
}

fn configure(b: *std.Build, module: *std.Build.Module, types: *std.Build.Module, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    module.addIncludePath(b.path("../include"));
    module.addImport("c", header(b, target, optimize));
    module.addImport("docs", b.addTranslateC(.{ .root_source_file = b.path(docs), .target = target, .optimize = optimize }).createModule());
    module.addImport("lw_types", types);
    module.addImport("refs", types.import_table.get("refs").?);
    module.addImport("api", b.createModule(.{ .root_source_file = b.path(api_source) }));
    module.addCSourceFile(.{ .file = b.path("../schema/labwright_rsrc_schema.c"), .flags = &(c_flags ++ .{"-DLW_BUILD"}) });
    module.addCSourceFiles(.{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_compress.c", "deflate_decompress.c", "zlib_compress.c", "zlib_decompress.c", "adler32.c", "crc32.c", "utils.c", "x86/cpu_features.c", "arm/cpu_features.c" },
        .flags = &.{"-fvisibility=hidden"},
    });
    return module;
}
