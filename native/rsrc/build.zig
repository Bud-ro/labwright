const std = @import("std");

const builtin = @import("builtin");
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
    const options = b.addOptions();
    options.addOption(bool, "assertions", b.option(bool, "assertions", "Check every lw.assert of the library (default true)") orelse true);
    const public = b.addModule(library_name, .{ .root_source_file = b.path(public_root), .target = target, .optimize = optimize, .link_libc = true, .pic = true });
    public.addOptions(options_module, options);
    public.addCSourceFiles(libdeflate(b));
    const static = b.addLibrary(.{ .name = library_name, .linkage = .static, .root_module = library(b, library_root, target, optimize, options) });
    const shared = b.addLibrary(.{ .name = library_name, .linkage = .dynamic, .root_module = library(b, library_root, target, optimize, options) });
    static.bundle_compiler_rt = true;
    static.bundle_ubsan_rt = true;
    if (target.result.ofmt == .elf) shared.setVersionScript(b.path("exports.map"));
    b.installArtifact(static);
    b.installArtifact(shared);
    b.installFile(header_path, "include/" ++ library_name ++ ".h");
    b.getInstallStep().dependOn(&b.addInstallFileWithDir(b.dependency("libdeflate", .{}).path("libdeflate.h"), .header, "libdeflate.h").step);

    const test_step = b.step("test", "Run the unit tests, the C binding test and the checks that the generated header and description are current");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = library(b, internal_root, target, optimize, options) })).step);
    const c_binding = b.addExecutable(.{ .name = "c_binding", .root_module = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true }) });
    c_binding.root_module.addCSourceFile(.{ .file = b.path("c_binding/c_binding.c"), .flags = &c_flags });
    c_binding.root_module.addIncludePath(b.path("include"));
    c_binding.root_module.linkLibrary(static);
    const fixture = tool(b, "tool/fixture.zig", options);
    const run_c_binding = b.addRunArtifact(c_binding);
    for (fixtures) |f| {
        const write = b.addRunArtifact(fixture);
        write.addArg(f);
        run_c_binding.addFileArg(write.captureStdOut(.{ .basename = b.fmt("{s}.rsrc", .{f}) }));
    }
    test_step.dependOn(&run_c_binding.step);
    const run_c_binding_on = b.addRunArtifact(c_binding);
    run_c_binding_on.addPassthruArgs();
    b.step("c-binding", "Run the C binding test on files: zig build c-binding -- FILE...").dependOn(&run_c_binding_on.step);

    const gen = tool(b, "tool/gen_abi.zig", options);
    const update = b.addUpdateSourceFiles();
    for ([_][2][]const u8{ .{ "header", header_path }, .{ "json", description } }) |out| {
        const check = b.addRunArtifact(gen);
        check.addDirectoryArg(b.path("src"));
        check.addArg(out[0]);
        check.addFileArg(b.path(out[1]));
        test_step.dependOn(&check.step);
        const run = b.addRunArtifact(gen);
        run.addDirectoryArg(b.path("src"));
        run.addArg(out[0]);
        update.addCopyFileToSource(run.captureStdOut(.{ .basename = std.Io.Dir.path.basename(out[1]) }), out[1]);
    }
    b.step("gen", "Regenerate " ++ header_path ++ " and " ++ description ++ " from " ++ library_root).dependOn(&update.step);

    const laws_optimize = b.option(std.lang.Optimize, "laws-optimize", "How the corpus laws and the library under them are compiled (default fast)") orelse .fast;
    const laws_module = b.createModule(.{ .root_source_file = b.path("laws/main.zig"), .target = target, .optimize = laws_optimize, .link_libc = true });
    laws_module.addImport(internal_module, library(b, internal_root, target, laws_optimize, options));
    const laws = b.addExecutable(.{ .name = "laws", .root_module = laws_module });
    const run_laws = b.addRunArtifact(laws);
    run_laws.addPassthruArgs();
    b.step("laws", "Hold a directory of files to the corpus laws: zig build laws -- CORPUS_DIR").dependOn(&run_laws.step);

    const install_docs = b.addInstallDirectory(.{ .source_dir = b.addObject(.{ .name = library_name, .root_module = library(b, public_root, target, optimize, options) }).getEmittedDocs(), .install_dir = .prefix, .install_subdir = "docs" });
    b.step("docs", "Write the browsable documentation of the library's Zig declarations to zig-out/docs").dependOn(&install_docs.step);
    const serve_docs = b.addRunArtifact(b.addExecutable(.{ .name = "serve_docs", .root_module = b.createModule(.{ .root_source_file = b.path("tool/serve_docs.zig"), .target = b.graph.host, .optimize = .Debug }) }));
    serve_docs.addDirectoryArg(install_docs.options.source_dir);
    serve_docs.addPassthruArgs();
    b.step("serve-docs", "Build the documentation and serve it on the loopback address: zig build serve-docs [-- PORT]").dependOn(&serve_docs.step);
    const code_pages = b.addRunArtifact(b.addExecutable(.{ .name = "code_pages", .root_module = b.createModule(.{ .root_source_file = b.path("tool/code_pages.zig"), .target = b.graph.host, .optimize = .Debug }) }));
    code_pages.addPassthruArgs();
    test_step.dependOn(&code_pages.producer.?.step);
    const write_code_pages = b.addUpdateSourceFiles();
    write_code_pages.addCopyFileToSource(code_pages.captureStdOut(.{ .basename = "code_pages.zig" }), code_pages_path);
    b.step("code-pages", "Rewrite " ++ code_pages_path ++ " from the WHATWG encoding indexes: zig build code-pages -- INDEX_DIR, which holds index-<name>.txt from https://encoding.spec.whatwg.org/").dependOn(&write_code_pages.step);
    lint(b);
}

const library_name = "labwright_rsrc";
const public_root = "src/labwright_rsrc.zig";
const internal_root = "src/internal.zig";
const library_root = "src/c.zig";
const internal_module = "labwright_rsrc_internal";
const options_module = "lw_options";
const fixtures = [_][]const u8{ "vi", "llb" };
const header_path = "include/" ++ library_name ++ ".h";
const description = "description/" ++ library_name ++ ".json";
const code_pages_path = "src/rsrc/code_pages.zig";

fn tool(b: *std.Build, root: []const u8, options: *std.Build.Step.Options) *std.Build.Step.Compile {
    const module = b.createModule(.{ .root_source_file = b.path(root), .target = b.graph.host, .optimize = .Debug });
    module.addImport(internal_module, library(b, internal_root, b.graph.host, .Debug, options));
    return b.addExecutable(.{ .name = std.Io.Dir.path.stem(root), .root_module = module });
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
        .include_dirs = &.{ b.path("src"), b.path("laws"), b.path("tool"), b.path("lint") },
        .include_files = &.{b.path("build.zig")},
        .exclude_files = &.{b.path(code_pages_path)},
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

const c_flags = [_][]const u8{ "-std=c23", "-Wall", "-Wextra", "-Werror" };

fn library(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, options: *std.Build.Step.Options) *std.Build.Module {
    const module = b.createModule(.{ .root_source_file = b.path(root), .target = target, .optimize = optimize, .link_libc = true, .pic = true });
    module.addOptions(options_module, options);
    module.addCSourceFiles(libdeflate(b));
    return module;
}

fn libdeflate(b: *std.Build) std.Build.Module.AddCSourceFilesOptions {
    return .{
        .root = b.dependency("libdeflate", .{}).path("lib"),
        .files = &.{ "deflate_compress.c", "deflate_decompress.c", "zlib_compress.c", "zlib_decompress.c", "adler32.c", "crc32.c", "utils.c", "x86/cpu_features.c", "arm/cpu_features.c" },
        .flags = &.{"-fvisibility=hidden"},
    };
}
