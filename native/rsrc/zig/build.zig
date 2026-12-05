const std = @import("std");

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
    module.addCSourceFile(.{ .file = b.path("../schema/labwright_rsrc_schema.c"), .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Werror" } });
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
