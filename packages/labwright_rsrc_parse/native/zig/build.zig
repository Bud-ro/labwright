const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const wasm = target.result.cpu.arch.isWasm();
    const libc = !wasm and !target.result.abi.isAndroid();
    const test_step = b.step("test", "Run the unit tests");
    const laws_optimize = b.option(std.builtin.Optimize, "laws-optimize", "How the law harness and the parser under it are compiled (default safe)") orelse .safe;

    const core = b.addModule("labwright_rsrc", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    useLibdeflate(b, core);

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
        if (target.result.ofmt == .elf) library.setVersionScript(b.path("exports.map"));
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
                .imports = &.{.{ .name = "labwright_rsrc", .module = coreModule(b, target, .ReleaseSafe) }},
            }),
        });
        const run_fuzz = b.addRunArtifact(fuzz);
        run_fuzz.addPassthruArgs();
        b.step("fuzz", "Parse, walk, inflate and emit mutations of a directory of VIs with safety checks on").dependOn(&run_fuzz.step);
        b.step("fuzz-exe", "Build the fuzzer alone").dependOn(&b.addInstallArtifact(fuzz, .{}).step);
        const laws = b.addExecutable(.{ .name = "lw-laws", .root_module = lawsModule(b, target, laws_optimize) });
        const run_laws = b.addRunArtifact(laws);
        run_laws.addDirectoryArg(b.path(goldens_dir));
        run_laws.addPassthruArgs();
        b.step("laws", "Hold a directory of VIs to the corpus laws and their committed snapshots").dependOn(&run_laws.step);
        b.step("laws-exe", "Build the law harness alone").dependOn(&b.addInstallArtifact(laws, .{}).step);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = lawsModule(b, target, .safe) })).step);

        const cells_test = b.addTest(.{ .root_module = cellsTool(b, target, .safe, "src/cells/root.zig", false) });
        b.step("cells-test", "Run the unit tests of the cell document").dependOn(&b.addRunArtifact(cells_test).step);
        const cells_laws = b.addExecutable(.{ .name = "cells-laws", .root_module = cellsTool(b, target, laws_optimize, "src/cells/tools/laws.zig", true) });
        const run_cells_laws = b.addRunArtifact(cells_laws);
        run_cells_laws.addDirectoryArg(b.path(goldens_dir));
        run_cells_laws.addPassthruArgs();
        b.step("cells-laws", "Hold a directory of VIs to the round trip of the cell document and its ledger golden").dependOn(&run_cells_laws.step);
        b.step("cells-laws-exe", "Build the cell law harness alone").dependOn(&b.addInstallArtifact(cells_laws, .{}).step);
        const cells_bench = b.addExecutable(.{ .name = "cells-bench", .root_module = cellsTool(b, target, optimize, "src/cells/tools/bench.zig", true) });
        const run_cells_bench = b.addRunArtifact(cells_bench);
        run_cells_bench.addPassthruArgs();
        b.step("cells-bench", "Time parse and emit of the cell document against today's parse").dependOn(&run_cells_bench.step);
        b.step("cells-bench-exe", "Build the cell benchmark alone").dependOn(&b.addInstallArtifact(cells_bench, .{}).step);
        const cells_edits = b.addExecutable(.{ .name = "cells-edits", .root_module = cellsTool(b, target, optimize, "src/cells/tools/edits.zig", true) });
        const run_cells_edits = b.addRunArtifact(cells_edits);
        run_cells_edits.addPassthruArgs();
        b.step("cells-edits", "Drive edits through cell versions and time them").dependOn(&run_cells_edits.step);
        b.step("cells-edits-exe", "Build the cell edit harness alone").dependOn(&b.addInstallArtifact(cells_edits, .{}).step);
        const cells_abi = b.createModule(.{
            .root_source_file = b.path("src/cells/c_abi.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{.{ .name = "cells", .module = cellsTool(b, target, optimize, "src/cells/root.zig", false) }},
        });
        const cells_library = b.addLibrary(.{ .name = "labwright_cells", .linkage = .dynamic, .root_module = cells_abi });
        if (target.result.ofmt == .elf) cells_library.setVersionScript(b.path("cells_exports.map"));
        b.step("cells-lib", "Build the shared library of the cell document alone").dependOn(&b.addInstallArtifact(cells_library, .{}).step);
    }

    const wasm_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const wasm_abi = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = wasm_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "labwright_rsrc", .module = coreModule(b, wasm_target, .ReleaseSmall) }},
    });
    const wasm_module = b.addExecutable(.{ .name = "labwright_rsrc", .root_module = wasm_abi });
    wasm_module.entry = .disabled;
    wasm_module.rdynamic = true;
    b.step("wasm", "Build the wasm32-freestanding module").dependOn(&b.addInstallArtifact(wasm_module, .{}).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi })).step);
}

const goldens_dir = "../../test";

fn useLibdeflate(b: *std.Build, core: *std.Build.Module) void {
    core.addCSourceFiles(.{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_decompress.c", "zlib_decompress.c", "adler32.c", "x86/cpu_features.c", "arm/cpu_features.c" },
        .flags = &.{ "-DFREESTANDING", "-ffreestanding", "-fvisibility=hidden" },
    });
}

fn cellsTool(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.Optimize, root: []const u8, harness: bool) *std.Build.Module {
    const core = coreModule(b, target, optimize);
    const cells = b.createModule(.{
        .root_source_file = b.path("src/cells/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "labwright_rsrc", .module = core }},
    });
    cells.addCSourceFiles(.{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_compress.c", "zlib_compress.c", "crc32.c" },
        .flags = &.{ "-DFREESTANDING", "-ffreestanding", "-fvisibility=hidden" },
    });
    if (!harness) return cells;
    const corpus = b.createModule(.{
        .root_source_file = b.path("src/laws/corpus.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "labwright_rsrc", .module = core }},
    });
    return b.createModule(.{
        .root_source_file = b.path(root),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "labwright_rsrc", .module = core },
            .{ .name = "cells", .module = cells },
            .{ .name = "corpus", .module = corpus },
        },
    });
}

fn coreModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.Optimize) *std.Build.Module {
    const core = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize });
    useLibdeflate(b, core);
    return core;
}

fn lawsModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.Optimize) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("src/laws/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{.{ .name = "labwright_rsrc", .module = coreModule(b, target, optimize) }},
    });
}
