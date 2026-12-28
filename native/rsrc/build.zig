const builtin = @import("builtin");
const std = @import("std");
const Dependency = struct { url: []const u8, hash: []const u8, lazy: bool = false };
const manifest: struct {
    name: @TypeOf(.labwright_rsrc),
    version: []const u8,
    dependencies: struct { libdeflate: Dependency, zlinter: Dependency },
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
    _ = configure(b, b.addModule("labwright_rsrc", .{ .root_source_file = b.path(public_root), .target = target, .optimize = optimize, .link_libc = true, .pic = true }));
    const static = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .static, .root_module = library(b, library_root, target, optimize) });
    const shared = b.addLibrary(.{ .name = "labwright_rsrc", .linkage = .dynamic, .root_module = library(b, library_root, target, optimize) });
    static.bundle_compiler_rt = true;
    static.bundle_ubsan_rt = true;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("exports.map"));
    b.installArtifact(static);
    b.installArtifact(shared);
    b.installFile(header_path, "include/labwright_rsrc.h");
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(b.dependency("libdeflate", .{}).path("libdeflate.h"), .header, "libdeflate.h").step);
    const laws_optimize = b.option(std.lang.Optimize, "laws-optimize", "How the corpus laws and the library under them are compiled (default fast)") orelse .fast;
    const laws_module = b.createModule(.{ .root_source_file = b.path("corpus_test/main.zig"), .target = target, .optimize = laws_optimize, .link_libc = true });
    laws_module.addImport(internal_module, library(b, internal_root, target, laws_optimize));
    const laws = b.addExecutable(.{ .name = "laws", .root_module = laws_module });
    const run_laws = b.addRunArtifact(laws);
    run_laws.addPassthruArgs();
    b.step("laws", "Hold a directory of files to the corpus laws: zig build laws -- CORPUS_DIR; re-pin corpus_test/digests.zig: zig build laws -- --pin-digests $PWD/corpus_test/digests.zig CORPUS_DIR").dependOn(&run_laws.step);
    b.step("laws-exe", "Build the corpus laws alone").dependOn(&b.addInstallArtifact(laws, .{}).step);
    next(b, target, optimize, laws_optimize);
    const unit_module = b.createModule(.{ .root_source_file = b.path("test/labwright_rsrc.zig"), .target = target, .optimize = optimize, .link_libc = true });
    unit_module.addImport(internal_module, library(b, internal_root, target, optimize));
    const fixture_names = b.addOptions();
    fixture_names.addOption([]const []const u8, "names", &fixtures);
    unit_module.addOptions("fixtures", fixture_names);
    const c_binding = b.addExecutable(.{ .name = "c_binding", .root_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true }) });
    c_binding.root_module.addCSourceFile(.{ .file = b.path("c_binding/c_binding.c"), .flags = &c_flags });
    c_binding.root_module.addIncludePath(b.path("include"));
    c_binding.root_module.linkLibrary(static);
    const run_c_binding = b.addRunArtifact(c_binding);
    const test_step = b.step("test", "Run the unit tests, the C binding tests and the checks that the generated header, description and fixtures are current");
    const doctests = library(b, public_root, target, optimize);
    doctests.addAnonymousImport("minimal.syntheticvi", .{ .root_source_file = b.path("test/fixtures/minimal.syntheticvi") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = doctests })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_module })).step);
    const public_module = b.createModule(.{ .root_source_file = b.path("test/public.zig"), .target = target, .optimize = optimize, .link_libc = true });
    public_module.addImport("labwright_rsrc", library(b, public_root, target, optimize));
    public_module.addAnonymousImport("minimal.syntheticvi", .{ .root_source_file = b.path("test/fixtures/minimal.syntheticvi") });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = public_module })).step);
    test_step.dependOn(&run_c_binding.step);
    const install_docs = b.addInstallDirectory(.{ .source_dir = b.addObject(.{ .name = "labwright_rsrc", .root_module = library(b, public_root, target, optimize) }).getEmittedDocs(), .install_dir = .prefix, .install_subdir = "docs" });
    b.step("docs", "Write the browsable documentation of the library's Zig declarations to zig-out/docs").dependOn(&install_docs.step);
    const serve_docs = b.addRunArtifact(b.addExecutable(.{ .name = "serve_docs", .root_module = b.createModule(.{ .root_source_file = b.path("tool/serve_docs.zig"), .target = b.graph.host, .optimize = .Debug }) }));
    serve_docs.addDirectoryArg(install_docs.options.source_dir);
    serve_docs.addPassthruArgs();
    b.step("serve-docs", "Build the documentation and serve it on the loopback address: zig build serve-docs [-- PORT]").dependOn(&serve_docs.step);
    const code_pages = b.addRunArtifact(b.addExecutable(.{ .name = "code_pages", .root_module = b.createModule(.{ .root_source_file = b.path("tool/code_pages.zig"), .target = b.graph.host, .optimize = .Debug }) }));
    code_pages.addPassthruArgs();
    test_step.dependOn(&code_pages.producer.?.step);
    const write_code_pages = b.addUpdateSourceFiles();
    write_code_pages.addCopyFileToSource(code_pages.captureStdOut(.{ .basename = "code_pages.zig" }), "src/text/code_pages.zig");
    write_code_pages.addCopyFileToSource(code_pages.captureStdOut(.{ .basename = "code_pages.zig" }), "next/rsrc/code_pages.zig");
    b.step("code-pages", "Rewrite src/text/code_pages.zig and next/rsrc/code_pages.zig from the WHATWG encoding indexes: zig build code-pages -- INDEX_DIR, which holds index-<name>.txt from https://encoding.spec.whatwg.org/").dependOn(&write_code_pages.step);
    const update = b.addUpdateSourceFiles();
    const fixture_tool = b.addExecutable(.{ .name = "gen_fixture", .root_module = configure(b, b.createModule(.{ .root_source_file = b.path("test/fixtures/gen.zig"), .target = b.graph.host, .optimize = .Debug, .link_libc = true })) });
    fixture_tool.root_module.addOptions("fixtures", fixture_names);
    for (fixtures) |name| {
        const path = b.fmt("test/fixtures/{s}.syntheticvi", .{name});
        run_c_binding.addArg(name);
        run_c_binding.addFileArg(b.path(path));
        const check = b.addRunArtifact(fixture_tool);
        check.addArg(name);
        check.addFileArg(b.path(path));
        test_step.dependOn(&check.step);
        const run = b.addRunArtifact(fixture_tool);
        run.addArg(name);
        update.addCopyFileToSource(run.captureStdOut(.{ .basename = std.Io.Dir.path.basename(path) }), path);
    }
    const api_tool = apiGenerator(b);
    for ([_][2][]const u8{ .{ "header", header_path }, .{ "json", description }, .{ "catalog", catalog } }) |out| {
        const check = b.addRunArtifact(api_tool);
        check.addFileArg(b.path(library_root));
        check.addArg(out[0]);
        check.addFileArg(b.path(out[1]));
        test_step.dependOn(&check.step);
        const run = b.addRunArtifact(api_tool);
        run.addFileArg(b.path(library_root));
        run.addArg(out[0]);
        update.addCopyFileToSource(run.captureStdOut(.{ .basename = std.Io.Dir.path.basename(out[1]) }), out[1]);
    }
    lint(b);
    b.step("gen", "Regenerate " ++ header_path ++ ", " ++ description ++ " and " ++ catalog ++ " from " ++ library_root ++ " and the catalog sources, and the fixtures from test/fixtures").dependOn(&update.step);
}

const public_root = "src/labwright_rsrc.zig";
const internal_root = "src/internal.zig";
const library_root = "src/c.zig";
const internal_module = "labwright_rsrc_internal";
const fixtures = [_][]const u8{ "minimal", "compressed", "heap", "nested" };
const header_path = "include/labwright_rsrc.h";
const description = "description/labwright_rsrc.json";
const catalog = "description/labwright_rsrc_catalog.json";

fn apiGenerator(b: *std.Build) *std.Build.Step.Compile {
    const tool = b.createModule(.{ .root_source_file = b.path("tool/gen_api.zig"), .target = b.graph.host, .optimize = .Debug });
    tool.addImport(internal_module, library(b, internal_root, b.graph.host, .Debug));
    return b.addExecutable(.{ .name = "gen_api", .root_module = tool });
}

fn lint(b: *std.Build) void {
    const step = b.step("lint", "Lint the Zig sources with zlinter: zig build lint [-- --max-warnings 0]");
    if (!fetched("zlinter")) {
        step.dependOn(&b.addFail("zlinter is not in the global cache; fetch it once with the network: zig fetch " ++ manifest.dependencies.zlinter.url).step);
        return;
    }
    const zlinter = b.lazyImport(@This(), "zlinter") orelse return;
    var builder = zlinter.builder(b, .{});
    builder.addRule(.{ .builtin = .declaration_naming }, .{ .exclude_export = true, .decl_name_min_len = .off, .decl_name_max_len = .off });
    builder.addRule(.{ .builtin = .field_naming }, .{
        .struct_field_that_is_type = .off,
        .error_field_min_len = .off,
        .error_field_max_len = .off,
        .enum_field_min_len = .off,
        .enum_field_max_len = .off,
        .struct_field_min_len = .off,
        .struct_field_max_len = .off,
        .union_field_min_len = .off,
        .union_field_max_len = .off,
    });
    builder.addRule(.{ .builtin = .function_naming }, .{ .exclude_export = true });
    builder.addRule(.{ .builtin = .file_naming }, .{});
    builder.addRule(.{ .builtin = .no_redundant_comptime }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .no_unused }, .{ .container_declaration = .@"error" });
    builder.addRule(.{ .builtin = .require_exhaustive_enum_switch }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .switch_case_ordering }, .{ .else_is_last = .@"error" });
    builder.addRule(.{ .builtin = .no_orelse_unreachable }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .no_swallow_error }, .{ .detect_catch_unreachable = .@"error", .detect_empty_catch = .@"error", .detect_empty_else = .@"error", .detect_else_unreachable = .@"error" });
    builder.addRule(.{ .builtin = .no_empty_block }, .{});
    builder.addRule(.{ .builtin = .no_literal_only_bool_expression }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .no_deprecated }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .import_ordering }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .require_fmt }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .require_braces }, .{ .if_statement = .{ .@"error" = .multi_line_only }, .for_statement = .{ .@"error" = .multi_line_only }, .catch_statement = .{ .@"error" = .multi_line_only } });
    builder.addRule(.{ .builtin = .no_comment_out_code }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .no_panic }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .no_global_vars }, .{ .severity = .@"error" });
    builder.addRule(.{ .builtin = .no_inferred_error_unions }, .{ .severity = .off });
    const zlinter_module = b.dependency("zlinter", .{}).module("zlinter");
    builder.addRule(.{ .custom = .{ .name = "doc_mark", .path = "lint/doc_mark.zig" } }, .{});
    builder.addRule(.{ .custom = .{ .name = "one_export", .path = "lint/one_export.zig" } }, .{ .severity = .@"error", .allow_types = false });
    builder.addRule(.{ .custom = .{ .name = "no_redundant_name", .path = "lint/no_redundant_name.zig" } }, .{ .severity = .@"error", .exclude_private = false });
    builder.addRule(.{ .custom = .{ .name = "example_tests", .path = "lint/example_tests.zig" } }, .{ .severity = .off });
    inline for (custom_rules) |name| {
        const path = "lint/" ++ name ++ ".zig";
        const tests = b.addTest(.{ .root_module = b.createModule(.{ .root_source_file = b.path(path), .target = b.graph.host, .imports = &.{.{ .name = "zlinter", .module = zlinter_module }} }) });
        step.dependOn(&b.addRunArtifact(tests).step);
    }
    builder.setCompileUnits(&.{.all});
    builder.addPaths(.{
        .include_dirs = &.{ b.path("src"), b.path("next"), b.path("tool"), b.path("test"), b.path("corpus_test"), b.path("lint") },
        .include_files = &.{b.path("build.zig")},
        .exclude_files = &.{ b.path("src/text/code_pages.zig"), b.path("next/rsrc/code_pages.zig") },
    });
    step.dependOn(builder.build());
}

const custom_rules = [_][]const u8{ "doc_mark", "one_export", "no_redundant_name", "example_tests" };

fn fetched(comptime name: []const u8) bool {
    inline for (@import("root").dependencies.root_deps) |dep| {
        if (comptime std.mem.eql(u8, dep[0], name)) return std.Build.package_map.get(dep[1]).?.available;
    }
    @compileError("build.zig.zon declares no dependency named " ++ name);
}

const next_internal_root = "next/internal.zig";
const next_internal_module = "labwright_rsrc_next";

fn next(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, laws_optimize: std.lang.Optimize) void {
    const options = b.addOptions();
    options.addOption(bool, "assertions", b.option(bool, "assertions", "Check every lw.assert of the library under next/ (default true)") orelse true);
    const tests = b.addTest(.{ .root_module = nextLibrary(b, target, optimize, options) });
    const test_step = b.step("next-test", "Run the unit tests of the library under next/, its C binding tests and the checks that its generated header and description are current");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const static = b.addLibrary(.{ .name = next_name, .linkage = .static, .root_module = nextModule(b, next_c_root, target, optimize, options) });
    const shared = b.addLibrary(.{ .name = next_name, .linkage = .dynamic, .root_module = nextModule(b, next_c_root, target, optimize, options) });
    static.bundle_compiler_rt = true;
    static.bundle_ubsan_rt = true;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("next/exports.map"));
    b.installArtifact(static);
    b.installArtifact(shared);
    b.installFile(next_header, "include/" ++ next_name ++ ".h");
    const gen = b.addExecutable(.{ .name = "gen_abi", .root_module = nextModule(b, "next/gen_abi.zig", b.graph.host, .Debug, options) });
    const update = b.addUpdateSourceFiles();
    for ([_][2][]const u8{ .{ "header", next_header }, .{ "json", next_description } }) |out| {
        const check = b.addRunArtifact(gen);
        check.addDirectoryArg(b.path("next"));
        check.addArg(out[0]);
        check.addFileArg(b.path(out[1]));
        test_step.dependOn(&check.step);
        const run = b.addRunArtifact(gen);
        run.addDirectoryArg(b.path("next"));
        run.addArg(out[0]);
        update.addCopyFileToSource(run.captureStdOut(.{ .basename = std.Io.Dir.path.basename(out[1]) }), out[1]);
    }
    b.step("next-gen", "Regenerate " ++ next_header ++ " and " ++ next_description ++ " from next/c.zig").dependOn(&update.step);
    const c_binding = b.addExecutable(.{ .name = "c_binding_next", .root_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true }) });
    c_binding.root_module.addCSourceFile(.{ .file = b.path("c_binding/c_binding_next.c"), .flags = &c_flags });
    c_binding.root_module.addIncludePath(b.path("include"));
    c_binding.root_module.linkLibrary(static);
    const run_c_binding = b.addRunArtifact(c_binding);
    for (fixtures) |name| run_c_binding.addFileArg(b.path(b.fmt("test/fixtures/{s}.syntheticvi", .{name})));
    test_step.dependOn(&run_c_binding.step);
    const run_c_binding_on = b.addRunArtifact(c_binding);
    run_c_binding_on.addPassthruArgs();
    b.step("next-c-binding", "Run the C binding test of the library under next/ on files: zig build next-c-binding -- FILE...").dependOn(&run_c_binding_on.step);
    const laws_module = b.createModule(.{ .root_source_file = b.path("next/laws/main.zig"), .target = target, .optimize = laws_optimize, .link_libc = true });
    laws_module.addImport(next_internal_module, nextLibrary(b, target, laws_optimize, options));
    const laws = b.addExecutable(.{ .name = "next-laws", .root_module = laws_module });
    const run_laws = b.addRunArtifact(laws);
    run_laws.addPassthruArgs();
    b.step("next-laws", "Hold a directory of files to the corpus laws of the library under next/: zig build next-laws -- CORPUS_DIR").dependOn(&run_laws.step);
}

const next_name = "labwright_rsrc_next";
const next_c_root = "next/c.zig";
const next_header = "include/" ++ next_name ++ ".h";
const next_description = "description/" ++ next_name ++ ".json";

fn nextLibrary(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options: *std.Build.Step.Options) *std.Build.Module {
    return nextModule(b, next_internal_root, target, optimize, options);
}

fn nextModule(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options: *std.Build.Step.Options) *std.Build.Module {
    const module = library(b, root, target, optimize);
    module.addOptions("lw_options", options);
    return module;
}

const c_flags = [_][]const u8{ "-std=c23", "-Wall", "-Wextra", "-Werror" };

fn library(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    return configure(b, b.createModule(.{ .root_source_file = b.path(root), .target = target, .optimize = optimize, .link_libc = true, .pic = true }));
}

fn configure(b: *std.Build, module: *std.Build.Module) *std.Build.Module {
    module.addCSourceFiles(.{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_compress.c", "deflate_decompress.c", "zlib_compress.c", "zlib_decompress.c", "adler32.c", "crc32.c", "utils.c", "x86/cpu_features.c", "arm/cpu_features.c" },
        .flags = &.{"-fvisibility=hidden"},
    });
    return module;
}
