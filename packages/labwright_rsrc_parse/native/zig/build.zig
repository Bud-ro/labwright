const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const wasm = target.result.cpu.arch.isWasm();
    const libc = !wasm and !target.result.abi.isAndroid();

    const core = b.addModule("labwright_rsrc", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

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
                .imports = &.{.{
                    .name = "labwright_rsrc",
                    .module = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = .ReleaseSafe }),
                }},
            }),
        });
        const run_fuzz = b.addRunArtifact(fuzz);
        run_fuzz.addPassthruArgs();
        b.step("fuzz", "Parse, walk, inflate and emit mutations of a directory of VIs with safety checks on").dependOn(&run_fuzz.step);
        b.step("fuzz-exe", "Build the fuzzer alone").dependOn(&b.addInstallArtifact(fuzz, .{}).step);
    }

    const wasm_target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const wasm_abi = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = wasm_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{
            .name = "labwright_rsrc",
            .module = b.createModule(.{ .root_source_file = b.path("src/root.zig"), .target = wasm_target, .optimize = .ReleaseSmall }),
        }},
    });
    const wasm_module = b.addExecutable(.{ .name = "labwright_rsrc", .root_module = wasm_abi });
    wasm_module.entry = .disabled;
    wasm_module.rdynamic = true;
    b.step("wasm", "Build the wasm32-freestanding module").dependOn(&b.addInstallArtifact(wasm_module, .{}).step);

    const tests = b.addTest(.{ .root_module = core });
    const abi_tests = b.addTest(.{ .root_module = abi });
    const test_step = b.step("test", "Run the unit tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
}
