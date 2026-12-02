const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const wasm = target.result.cpu.arch.isWasm();
    const libc = !wasm and !target.result.abi.isAndroid();
    const test_step = b.step("test", "Run the unit tests");
    const laws_optimize = b.option(std.builtin.Optimize, "laws-optimize", "How the law harness and the parser under it are compiled (default safe)") orelse .safe;

    const wanted_codec = b.option(Codec, "codec", "What inflates: system zlib (default where the target is this host), system libdeflate, or the Zig decoder of this library (default elsewhere)");

    const core = b.addModule("labwright_rsrc", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    useCodec(b, core, wanted_codec);

    const abi = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = libc,
        .imports = &.{.{ .name = "labwright_rsrc", .module = core }},
    });
    if (wasm) {
        const module = b.addExecutable(.{ .name = "labwright_rsrc", .root_module = abi });
        module.entry = .disabled;
        module.rdynamic = true;
        b.installArtifact(module);
    } else {
        const library = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .dynamic, .root_module = abi });
        b.installArtifact(library);
        b.step("lib", "Build the shared library alone").dependOn(&b.addInstallArtifact(library, .{}).step);
        const bench = b.addExecutable(.{
            .name = "lw-bench",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/bench.zig"),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .imports = &.{.{ .name = "labwright_rsrc", .module = core }},
            }),
        });
        b.installArtifact(bench);
        const run_bench = b.addRunArtifact(bench);
        run_bench.addPassthruArgs();
        b.step("bench", "Parse a directory of VIs and report the throughput").dependOn(&run_bench.step);
        const fuzz = b.addExecutable(.{
            .name = "lw-fuzz",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/fuzz.zig"),
                .target = target,
                .optimize = .ReleaseSafe,
                .link_libc = true,
                .imports = &.{.{ .name = "labwright_rsrc", .module = coreModule(b, target, .ReleaseSafe, wanted_codec) }},
            }),
        });
        const run_fuzz = b.addRunArtifact(fuzz);
        run_fuzz.addPassthruArgs();
        b.step("fuzz", "Parse, walk, inflate and emit mutations of a directory of VIs with safety checks on").dependOn(&run_fuzz.step);
        b.step("fuzz-exe", "Build the fuzzer alone").dependOn(&b.addInstallArtifact(fuzz, .{}).step);
        const laws = b.addExecutable(.{ .name = "lw-laws", .root_module = lawsModule(b, target, laws_optimize, wanted_codec) });
        const run_laws = b.addRunArtifact(laws);
        run_laws.addDirectoryArg(b.path(goldens_dir));
        run_laws.addPassthruArgs();
        b.step("laws", "Hold a directory of VIs to the corpus laws and their committed snapshots").dependOn(&run_laws.step);
        b.step("laws-exe", "Build the law harness alone").dependOn(&b.addInstallArtifact(laws, .{}).step);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = lawsModule(b, target, .safe, wanted_codec) })).step);
    }

    const wasm_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const wasm_abi = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = wasm_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "labwright_rsrc", .module = coreModule(b, wasm_target, .ReleaseSmall, .zig) }},
    });
    const wasm_module = b.addExecutable(.{ .name = "labwright_rsrc", .root_module = wasm_abi });
    wasm_module.entry = .disabled;
    wasm_module.rdynamic = true;
    b.step("wasm", "Build the wasm32-freestanding module").dependOn(&b.addInstallArtifact(wasm_module, .{}).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi })).step);
}

const goldens_dir = "../../test";

const Codec = enum { zlib, libdeflate, zig };

const CLibrary = struct { name: []const u8, header: []const u8 };

fn cLibrary(codec: Codec) ?CLibrary {
    return switch (codec) {
        .zlib => .{ .name = "z", .header = "zlib.h" },
        .libdeflate => .{ .name = "deflate", .header = "libdeflate.h" },
        .zig => null,
    };
}

fn hasSystemZlib(b: *std.Build, target: std.Build.ResolvedTarget) bool {
    const host = b.graph.host.result;
    return target.query.isNativeOs() and target.query.isNativeAbi() and target.result.cpu.arch == host.cpu.arch and target.result.os.tag != .windows;
}

fn useCodec(b: *std.Build, core: *std.Build.Module, wanted: ?Codec) void {
    const target = core.resolved_target.?;
    const codec = wanted orelse if (hasSystemZlib(b, target)) Codec.zlib else Codec.zig;
    const options = b.addOptions();
    options.addOption(Codec, "codec", codec);
    core.addOptions("build_options", options);
    const library = cLibrary(codec) orelse return;
    const include = b.addWriteFiles().add("codec.h", b.fmt("#include <{s}>\n", .{library.header}));
    const translated = b.addTranslateC(.{ .root_source_file = include, .target = target, .optimize = core.optimize.? });
    core.addImport("codec_c", translated.createModule());
    core.link_libc = true;
    core.linkSystemLibrary(library.name, .{});
}

fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.Optimize, wanted: ?Codec) *std.Build.Module {
    const core = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize });
    useCodec(b, core, wanted);
    return core;
}

fn lawsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.Optimize, wanted: ?Codec) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("src/laws/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "labwright_rsrc", .module = coreModule(b, target, optimize, wanted) }},
    });
}
