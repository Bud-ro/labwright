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
    const verify = b.option(bool, "verify-decode", "Re-encode every decoded section at parse and keep it opaque unless the bytes match (default on)") orelse true;
    const static = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .static, .root_module = library(b, target, optimize, verify) });
    const shared = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .dynamic, .root_module = library(b, target, optimize, verify) });
    static.bundle_compiler_rt = true;
    static.bundle_ubsan_rt = true;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("exports.map"));
    b.installArtifact(static);
    b.installArtifact(shared);
    b.installFile("../include/labwright_rsrc.h", "include/labwright_rsrc.h");
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(b.dependency("libdeflate", .{}).path("libdeflate.h"), .header, "libdeflate.h").step);
    const laws_optimize = b.option(std.builtin.OptimizeMode, "laws-optimize", "How the corpus laws and the library under them are compiled (default fast)") orelse .fast;
    const laws_module = b.createModule(.{ .root_source_file = b.path("src/laws/main.zig"), .target = target, .optimize = laws_optimize, .link_libc = true });
    const laws_library = library(b, target, laws_optimize, verify);
    laws_module.addImport("labwright_rsrc", laws_library);
    laws_module.addImport("c", laws_library.import_table.get("c").?);
    const laws = b.addExecutable(.{ .name = "laws", .root_module = laws_module });
    const run_laws = b.addRunArtifact(laws);
    run_laws.addPassthruArgs();
    b.step("laws", "Hold a directory of files to the corpus laws: zig build laws -- CORPUS_DIR").dependOn(&run_laws.step);
    b.step("laws-exe", "Build the corpus laws alone").dependOn(&b.addInstallArtifact(laws, .{}).step);
    const tests = b.addTest(.{ .root_module = library(b, target, optimize, true) });
    b.step("test", "Run the unit tests").dependOn(&b.addRunArtifact(tests).step);
}

fn library(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, verify: bool) *std.Build.Module {
    const module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
    });
    module.addIncludePath(b.path("../include"));
    module.addImport("c", b.addTranslateC(.{ .root_source_file = b.path("../include/labwright_rsrc.h"), .target = target, .optimize = optimize }).createModule());
    module.addCSourceFile(.{ .file = b.path("../schema/labwright_rsrc_schema.c"), .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror", "-DLW_BUILD" } });
    module.addCSourceFiles(.{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_compress.c", "deflate_decompress.c", "zlib_compress.c", "zlib_decompress.c", "adler32.c", "crc32.c", "utils.c", "x86/cpu_features.c", "arm/cpu_features.c" },
        .flags = &.{"-fvisibility=hidden"},
    });
    const options = b.addOptions();
    options.addOption(bool, "verify_decode", verify);
    module.addOptions("build_options", options);
    return module;
}
