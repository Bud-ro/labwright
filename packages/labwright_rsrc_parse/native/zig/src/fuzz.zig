const std = @import("std");
const lw = @import("labwright_rsrc");

const extensions = [_][]const u8{ ".vi", ".ctl", ".vim", ".vit", ".ctt", ".llb", ".mnu" };
const interesting = [_]u8{ 0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x14, 0x19, 0x25, 0x56, 0x58, 0x7f, 0x80, 0xc4, 0xc5, 0xc6, 0xfb, 0xfd, 0xfe, 0xff };
const max_edits = 4;
const max_edit_payload = 4096;
const max_changes = 4;
const max_fill = 8;
const max_copy = 64;
const word_len = 4;
const random_prefix = 64;
const cut_file_every = 7;
const cut_heap_every = 5;
const cut_stream_every = 5;
const stray_edit_odds = 8;
const cut_types_every = 5;
const cut_maps_every = 4;
const space_context_odds = 4;
const wild_run_odds = 4;
const max_spec_words = 6;
const cut_block_odds = 4;
const grow_block_odds = 4;
const intact_block_odds = 4;
const unversioned_block_odds = 8;
const legacy_version = [_]u8{ 8, 0, 0x80, 0 };
const max_grow = 8;
const max_lattice_types = 40;
const max_lattice_members = 3;
const max_lattice_data = 48;
const max_lattice_reach = 2;
const lattice_cycle_odds = 64;
const lattice_cluster_odds = 16;
const bare_version = [_]u8{ 0x12, 0, 0x80, 0 };

const Change = enum { flip_bit, interesting_byte, random_byte, fill, copy, random_word };
const heap_tags = [_]u32{ lw.heap.tagWord(.block_diagram), lw.heap.tagWord(.front_panel) };

var current_file: usize = 0;
var current_round: usize = 0;
var current_stage: Stage = .file;
var pictures_counted: usize = 0;
var pictures_inflated: usize = 0;
var links_checked: usize = 0;
var links_stopped: usize = 0;
var link_entries: usize = 0;
var instances_paired: usize = 0;
var code_located: usize = 0;
var accounted: u64 = 0;
var instance_files: usize = 0;
var instance_files_parsed: usize = 0;

const Stage = enum { file, account, instance, heap, stream, emit, types, maps, spaces, blocks, links, lattice };

pub const panic = std.debug.FullPanic(reportingPanic);

fn reportingPanic(message: []const u8, first_trace_addr: ?usize) noreturn {
    std.debug.print("fuzz case: file {d} round {d} stage {t}\n", .{ current_file, current_round, current_stage });
    std.debug.defaultPanic(message, first_trace_addr);
}

fn isVi(path: []const u8) bool {
    for (extensions) |extension| {
        if (path.len >= extension.len and std.ascii.eqlIgnoreCase(path[path.len - extension.len ..], extension)) return true;
    }
    return false;
}

fn mutate(random: std.Random, data: []u8) void {
    if (data.len == 0) return;
    const count = 1 + random.uintLessThan(usize, max_changes);
    for (0..count) |_| {
        const at = random.uintLessThan(usize, data.len);
        switch (random.enumValue(Change)) {
            .flip_bit => data[at] ^= @as(u8, 1) << random.int(u3),
            .interesting_byte => data[at] = interesting[random.uintLessThan(usize, interesting.len)],
            .random_byte => data[at] = random.int(u8),
            .fill => {
                const run = @min(data.len - at, 1 + random.uintLessThan(usize, max_fill));
                @memset(data[at..][0..run], interesting[random.uintLessThan(usize, interesting.len)]);
            },
            .copy => {
                const run = @min(data.len - at, 1 + random.uintLessThan(usize, max_copy));
                const from = random.uintLessThan(usize, data.len - run + 1);
                std.mem.copyForwards(u8, data[at..][0..run], data[from..][0..run]);
            },
            .random_word => {
                const run = @min(data.len - at, word_len);
                random.bytes(data[at..][0..run]);
            },
        }
    }
}

const Member = struct { at: usize, len: usize };

fn memberOf(random: std.Random, library: *const lw.Doc) ?Member {
    const sections = library.tables.section;
    if (sections.len == 0) return null;
    const start = random.uintLessThan(usize, sections.len);
    for (0..sections.len) |step| {
        const row = (start + step) % sections.len;
        if (sections.items(.tag)[row] == lw.catalogue.BlockTag.ucrf.word()) return .{ .at = sections.items(.stored_at)[row], .len = sections.items(.stored_len)[row] };
    }
    return null;
}

fn mutateInfo(random: std.Random, data: []u8) void {
    if (data.len < lw.container.header_size) return;
    const info_offset: usize = std.mem.readInt(u32, data[lw.container.header.info_offset..][0..word_len], .big);
    if (info_offset >= data.len) return mutate(random, data);
    mutate(random, if (random.boolean()) data[0..lw.container.header_size] else data[info_offset..]);
}

fn checkLinks(doc: *const lw.Doc) void {
    const tables = &doc.tables;
    const infos = tables.link_info;
    const entries = tables.link_entry;
    var next: u64 = 0;
    for (0..infos.len) |info| {
        const section = @backingInt(infos.items(.section)[info]);
        if (section >= tables.section.len or !lw.links.holds(tables.section.items(.tag)[section])) @panic("a link info names no link section");
        const first = infos.items(.entries_first)[info];
        const count = infos.items(.entries_count)[info];
        if (first != next) @panic("the link entries of the sections do not lie back to back");
        next += count;
        if (next > entries.len) @panic("the entries of a link info leave the table");
        const walk = infos.items(.walk)[info];
        links_checked += 1;
        links_stopped += @intFromBool(walk == .stopped);
        link_entries += count;
        if (walk == .short or walk == .unread) {
            if (count != 0) @panic("an unwalked link info has entries");
            continue;
        }
        const terminator = tables.section.items(.body_len)[section] - lw.links.header.terminator_len;
        var at = infos.items(.entries_at)[info];
        if (at > terminator) @panic("the entries of a link info start past its terminator");
        for (first..first + count) |entry| {
            const end = entries.items(.end)[entry];
            if (entries.items(.at)[entry] != at or end < at + lw.links.entry.head_len or end > terminator) @panic("the link entries do not tile");
            const name_at = entries.items(.qualified_name_at)[entry];
            const path_at = entries.items(.path_at)[entry];
            if (name_at != 0 and (name_at < at or name_at > end)) @panic("a qualified name lies outside its entry");
            if (path_at != 0 and (path_at < at or @as(u64, path_at) + entries.items(.path_len)[entry] > end)) @panic("a path lies outside its entry");
            if (path_at == 0 and entries.items(.path_len)[entry] != 0) @panic("a path has a length and no place");
            at = end;
        }
        if (infos.items(.undecoded_at)[info] != at and count != 0) @panic("the walk of a link info does not stop where its entries end");
        if (walk == .walked and infos.items(.undecoded_at)[info] != terminator) @panic("a walked link info stops short of its terminator");
        if (walk == .unversioned and count != 0) @panic("a link info without a version has entries");
    }
    if (next != entries.len) @panic("the link infos do not account for every entry");
}

fn checkInstances(doc: *const lw.Doc) void {
    const tables = &doc.tables;
    const rows = tables.instance;
    var before: ?u32 = null;
    for (rows.items(.section), rows.items(.directory), rows.items(.slot_at)) |section_id, directory_id, slot_at| {
        const section = @backingInt(section_id);
        if (section >= tables.section.len or tables.block_decode.items(.layout)[section] != .instance_file) @panic("an instance names no instance file");
        if (before) |last| {
            if (section <= last) @panic("the instances are out of section order");
        }
        before = section;
        instances_paired += @intFromBool(slot_at != lw.instances.unlisted);
        if (slot_at == lw.instances.unlisted) continue;
        const directory = @backingInt(directory_id);
        if (directory >= section or tables.block_decode.items(.layout)[directory] != .instance_directory) @panic("an instance names no directory before it");
        const body = doc.body(directory_id);
        if (@as(u64, slot_at) + lw.instances.slot_len > body.len) @panic("the slot of an instance leaves its directory");
        if (lw.instances.name(body, slot_at).len >= lw.instances.slot_len) @panic("the name of an instance leaves its slot");
    }
}

fn checkCode(doc: *const lw.Doc) void {
    const tables = &doc.tables;
    const rows = tables.compiled_code;
    const code = lw.compiled_code;
    var next: u64 = 0;
    for (0..rows.len) |row| {
        const section = rows.items(.section)[row];
        if (@backingInt(section) >= tables.section.len or tables.block_decode.items(.layout)[@backingInt(section)] != .compiled_code) @panic("compiled code names no code section");
        const first = rows.items(.symbols_first)[row];
        const count = rows.items(.symbols_count)[row];
        if (first != next) @panic("the symbols of the code sections do not lie back to back");
        next += count;
        if (next > tables.code_symbol.len) @panic("the symbols of a code section leave the table");
        code_located += @intFromBool(rows.items(.fault)[row] == .none);
        if (rows.items(.fault)[row] != .none) {
            if (count != 0) @panic("code that is not located has symbols");
            continue;
        }
        const body = doc.body(section);
        const chunk_at = rows.items(.chunk_at)[row];
        if (rows.items(.pointer_at)[row] + code.pointer.word.len() > chunk_at) @panic("a code chunk starts before the pointer to it ends");
        var at: u64 = @as(u64, chunk_at) + code.lenOf(rows.items(.chunk)[row]);
        if (at > body.len) @panic("a code chunk leaves its body");
        for (tables.code_symbol.items(.at)[first..][0..count]) |symbol| {
            if (symbol != at) @panic("the symbols of a code chunk do not tile");
            at = code.nameEnd(body, symbol) orelse @panic("a symbol leaves its body");
        }
        if (at != body.len) @panic("a located code chunk does not end its body");
    }
    if (next != tables.code_symbol.len) @panic("the code sections do not account for every symbol");
}

fn checkAccount(gpa: std.mem.Allocator, doc: *const lw.Doc) !void {
    const totals = try lw.accounting.accountDoc(gpa, doc, 0, null);
    var parts: u64 = 0;
    for (lw.accounting.file_parts) |key| parts += totals.get(key);
    if (parts != totals.get(.file) or totals.get(.file) != doc.tables.file.len) @panic("the parts of a file do not sum to it");
    var inflated: u64 = 0;
    for (lw.accounting.inflated_parts) |key| inflated += totals.get(key);
    if (inflated != totals.get(.inflated)) @panic("the parts of the inflated payloads do not sum to them");
    accounted += totals.get(.sections);
}

fn checkDoc(doc: *const lw.Doc) void {
    checkLinks(doc);
    checkInstances(doc);
    checkCode(doc);
    const header: *const lw.tables.Header = @ptrCast(doc.block.ptr);
    if (header.size != doc.block.len) @panic("the header misstates the block");
    var sum: u64 = 0;
    for (header.column_offset, header.column_len, lw.tables.column_scalars) |offset, len, scalar| {
        const size: u64 = switch (scalar) {
            .u8 => 1,
            .u16, .i16 => 2,
            .u32, .i32 => 4,
            .f64 => 8,
        };
        const bytes = len * size;
        if (offset % size != 0) @panic("a column is misaligned");
        if (offset + bytes > doc.block.len) @panic("a column leaves the block");
        for (doc.block[@intCast(offset)..][0..@intCast(bytes)]) |byte| sum +%= byte;
    }
    std.mem.doNotOptimizeAway(sum);
    const tables = &doc.tables;
    const sections = tables.section;
    for (sections.items(.stored_at), sections.items(.stored_len), sections.items(.body_at), sections.items(.body_len), sections.items(.compressed)) |stored_at, stored_len, body_at, body_len, compressed| {
        if (@as(u64, stored_at) + stored_len > tables.file.len) @panic("a stored span leaves the file");
        const arena_len = if (compressed != 0) tables.inflated.len else tables.file.len;
        if (@as(u64, body_at) + body_len > arena_len) @panic("a body span leaves its arena");
    }
    for (sections.items(.name_at), sections.items(.name_len), sections.items(.name_offset)) |name_at, name_len, name_offset| {
        if (@as(u64, name_at) + name_len > tables.file.len) @panic("a section name leaves the file");
        if (name_len != 0 and (name_offset == lw.container.unnamed or tables.file[name_at - 1] != name_len)) @panic("a section name is not the string its descriptor names");
    }
    if (tables.inflated.len > lw.tables.max_inflated_bytes) @panic("the inflated arena passes its bound");
    const objects = tables.object;
    const strings: u64 = tables.strings.len;
    const details = tables.object_detail;
    for (details.items(.label_at), details.items(.label_len), details.items(.help_text_at), details.items(.help_text_len), details.items(.display_format_at), details.items(.display_format_len)) |label_at, label_len, help_at, help_len, format_at, format_len| {
        if (@as(u64, label_at) + label_len > strings or @as(u64, help_at) + help_len > strings or @as(u64, format_at) + format_len > strings) @panic("a text span leaves the strings");
    }
    for (details.items(.text_runs_first), details.items(.text_runs_count), details.items(.items_first), details.items(.items_count)) |runs_first, runs_count, items_first, items_count| {
        if (@as(u64, runs_first) + runs_count > tables.text_run.len) @panic("a text run range leaves the table");
        if (@as(u64, items_first) + items_count > tables.item.len) @panic("an item range leaves the table");
    }
    var refs: u32 = 0;
    for (objects.items(.refs_end), objects.items(.parent), objects.items(.bounds), objects.items(.color), objects.items(.detail), 0..) |refs_end, parent, bounds, color, detail, row| {
        if (refs_end < refs or refs_end > tables.ref.len) @panic("a ref range leaves the table");
        refs = refs_end;
        if (@backingInt(parent) >= @as(i64, @intCast(row))) @panic("a parent does not precede its child");
        if (@backingInt(bounds) >= @as(i64, @intCast(tables.object_bounds.len))) @panic("a bounds row leaves the table");
        if (@backingInt(color) >= @as(i64, @intCast(tables.object_color.len))) @panic("a colour row leaves the table");
        if (@backingInt(detail) >= @as(i64, @intCast(details.len))) @panic("a detail row leaves the table");
    }
    if (refs != tables.ref.len) @panic("the objects do not account for every ref");
    if (tables.strings.len > @as(u64, tables.file.len) + tables.inflated.len) @panic("the strings outgrow the heaps");
    if (objects.len > (@as(u64, tables.file.len) + tables.inflated.len) / lw.tables.min_object_bytes) @panic("the objects outgrow the heaps");
    for (tables.heap.items(.objects_first), tables.heap.items(.objects_count)) |first, count| {
        if (@as(u64, first) + count > objects.len) @panic("a heap's objects leave the table");
    }
    for (tables.item.items(.text_at), tables.item.items(.text_len)) |at, len| {
        if (@as(u64, at) + len > strings) @panic("an item leaves the strings");
    }
    for (tables.selector_string.items(.text_at), tables.selector_string.items(.text_len)) |at, len| {
        if (@as(u64, at) + len > strings) @panic("a selector string leaves the strings");
    }
    for (tables.plot_name.items(.text_at), tables.plot_name.items(.text_len)) |at, len| {
        if (@as(u64, at) + len > strings) @panic("a plot name leaves the strings");
    }
    for (tables.bd_frames.items(.selector_ranges_first), tables.bd_frames.items(.selector_ranges_count), tables.bd_frames.items(.selector_strings_first), tables.bd_frames.items(.selector_strings_count)) |ranges_first, ranges_count, strings_first, strings_count| {
        if (@as(u64, ranges_first) + ranges_count > tables.selector_range.len) @panic("a selector range leaves the table");
        if (@as(u64, strings_first) + strings_count > tables.selector_string.len) @panic("a selector string range leaves the table");
    }
    var spans: u64 = 0;
    for (tables.heap.items(.spans_first), tables.heap.items(.spans_count), tables.heap.items(.section), tables.heap.items(.framed_end)) |first, count, section, framed_end| {
        if (first != spans or spans + count > tables.span.len) @panic("a heap's spans leave the table");
        spans += count;
        if (framed_end > sections.items(.body_len)[@backingInt(section)]) @panic("a heap is framed past its body");
        for (tables.span.items(.bytes_at)[first..][0..count], tables.span.items(.bytes_len)[first..][0..count], tables.span.items(.header_len)[first..][0..count]) |at, len, header_len| {
            if (@as(u64, at) + len > framed_end or header_len > len) @panic("a span leaves its heap");
        }
    }
    if (spans != tables.span.len) @panic("the heaps do not account for every span");
    for (tables.span.items(.object)) |object| {
        if (@backingInt(object) >= @as(i64, @intCast(objects.len))) @panic("a span's object leaves the table");
    }
    var span_text: u64 = 0;
    var texted: u64 = 0;
    for (tables.span_text.items(.span), tables.span_text.items(.text_at), tables.span_text.items(.text_len)) |span, at, len| {
        if (@backingInt(span) < texted or @backingInt(span) >= tables.span.len) @panic("a span text names no span in order");
        texted = @as(u64, @backingInt(span)) + 1;
        if (at != span_text) @panic("the span texts do not lie back to back");
        span_text += len;
    }
    if (span_text != tables.span_strings.len) @panic("the span texts do not account for the span strings");
    if (tables.span_strings.len > @as(u64, tables.file.len) + tables.inflated.len) @panic("the span strings outgrow the heaps");
    checkTypes(doc);
    checkBlocks(doc);
    for (tables.fp_graph.items(.plot_names_first), tables.fp_graph.items(.plot_names_count), tables.fp_graph.items(.plot_colors_first), tables.fp_graph.items(.plot_colors_count)) |names_first, names_count, colors_first, colors_count| {
        if (@as(u64, names_first) + names_count > tables.plot_name.len) @panic("a plot name range leaves the table");
        if (@as(u64, colors_first) + colors_count > tables.plot_color.len) @panic("a plot color range leaves the table");
    }
}

fn checkBlocks(doc: *const lw.Doc) void {
    const tables = &doc.tables;
    const rows = tables.block_decode;
    if (rows.len != 0 and rows.len != tables.section.len) @panic("the sections do not each have a block row");
    var items: u64 = 0;
    var bodies: u64 = 0;
    for (rows.items(.layout), rows.items(.fault), rows.items(.fault_at), rows.items(.end), rows.items(.undecoded), rows.items(.items_first), rows.items(.items_count), tables.section.items(.tag)[0..rows.len], tables.section.items(.body_len)[0..rows.len], 0..) |layout, fault, fault_at, end, undecoded, first, count, tag, body_len, section| {
        if (layout != lw.block_layouts.layoutOf(tag, doc.body(@fromBackingInt(@intCast(section))))) @panic("a block row names a layout its tag does not declare");
        if (first != items) @panic("the block items do not lie back to back");
        items += count;
        if (fault == .unread) continue;
        if (layout != .none) bodies += body_len;
        if (fault_at > body_len or end > body_len or undecoded > end) @panic("a block row leaves its body");
        if ((fault == .none and layout != .none and end != body_len) or (fault != .none and count != 0)) @panic("a block row misstates how far it tiles");
        if (fault != .none or layout == .none) continue;
        const slots = lw.blocks.markSlots(lw.block_layouts.fieldsOf(layout));
        const placed = tables.block_item.items(.at)[first..][0..count];
        if (count < slots) @panic("a block row holds fewer items than its layout places fields");
        inline for (.{ placed[0..slots], placed[slots..] }) |ordered| {
            var before: u32 = 0;
            for (ordered) |at| {
                if (at < before or at > body_len) @panic("a block item leaves its body or its order");
                before = at;
            }
        }
    }
    if (items != tables.block_item.len) @panic("the block rows do not account for every item");
    if (bodies > @as(u64, tables.file.len) + tables.inflated.len) @panic("the bodies read for blocks outgrow the bytes");
}

fn touch(comptime field: lw.blocks.Field, value: anytype) std.mem.Allocator.Error!usize {
    return switch (field.kind) {
        .int, .float => @sizeOf(@TypeOf(value)),
        .version => lw.blocks.version_scalar.word.len(),
        .constant, .bytes, .unknown, .pstr, .slot_pstr, .variant, .types => value.len,
        .words => |words| sum: {
            var total: usize = 0;
            for (0..value.len()) |index| total += @sizeOf(@TypeOf(value.at(index)));
            break :sum total + 0 * words.stride;
        },
        .pstrs => sum: {
            var strings = value;
            var total: usize = 0;
            while (strings.next()) |text| total += lw.blocks.pascal_length_len + text.len;
            break :sum total;
        },
        .records => |records| sum: {
            var run = value;
            var total: usize = 0;
            while (try run.next()) |record| total += try touchRecord(records.fields, &record);
            break :sum total;
        },
    };
}

fn touchRecord(comptime list: []const lw.blocks.Field, record: *const lw.blocks.Record(list)) std.mem.Allocator.Error!usize {
    var total: usize = 0;
    inline for (list, 0..) |field, index| {
        const value = record.get(field.name);
        if (field.optional) {
            if (value) |held| total += try touch(field, held);
        } else total += try touch(field, value);
        if (field.kind == .pstr) total += lw.blocks.pascal_length_len;
        if (field.kind == .variant or field.kind == .slot_pstr) total += record.starts[index + 1] - record.starts[index] - value.len;
    }
    return total;
}

fn fuzzBlock(gpa: std.mem.Allocator, layout: lw.tables.BlockLayout, body: []const u8, version: ?lw.blocks.Version) !bool {
    const context: lw.blocks.Context = .{ .gpa = gpa, .version = version };
    const reads_version = lw.blocks.readsVersion(lw.block_layouts.fieldsOf(layout));
    const decoded = if (reads_version) try lw.blocks.check(gpa, layout, body, version) else lw.blocks.decode(layout, body);
    const fault = decoded.fault;
    if (decoded.fault_at > body.len or decoded.end > body.len or decoded.undecoded > decoded.end) @panic("a decoded block leaves its body");
    switch (layout) {
        .none => unreachable,
        inline else => |declared| {
            const view = try lw.blocks.View(declared).initIn(context, body);
            if ((view == null) != (fault != .none)) @panic("the view and the decoder of a block disagree");
            if (view) |record| {
                if (try touchRecord(comptime lw.block_layouts.fieldsOf(declared), &record) != body.len) @panic("the fields of a view do not account for its body");
            }
        },
    }
    if (try lw.images.account(gpa, layout, body)) |counted| {
        if (fault != .none) @panic("a faulted picture is counted");
        if (counted.inflated_content_bytes > lw.images.max_inflated_content) @panic("a picture inflates past its bound");
        if (counted.fault != @backingInt(lw.tables.BlockFault.none)) return false;
        pictures_counted += 1;
        pictures_inflated += @intFromBool(counted.inflated_content_bytes != 0);
        if (@as(u64, counted.model_bytes) + counted.copied_bytes != body.len) @panic("the count of a picture does not tile its body");
        if (counted.crc_verified > counted.chunks or counted.compressed_content_bytes > counted.copied_bytes) @panic("a picture counts more than it holds");
    }
    return fault == .none;
}

fn checkTypes(doc: *const lw.Doc) void {
    const tables = &doc.tables;
    const pools = tables.type_pool;
    const rows = tables.type;
    var types: u64 = 0;
    var words: u64 = 0;
    var texts: u64 = 0;
    var bodies: u64 = 0;
    var pool_bodies: u64 = 0;
    for (0..pools.len) |pool| {
        const section = @backingInt(pools.items(.section)[pool]);
        if (section >= tables.section.len) @panic("a type pool names no section");
        const body_len: u64 = tables.section.items(.body_len)[section];
        bodies += body_len;
        const first = pools.items(.types_first)[pool];
        const count = pools.items(.types_count)[pool];
        const bases = pools.items(.bases_count)[pool];
        if (first != types or pools.items(.bases_first)[pool] != types + count) @panic("the type rows of the pools do not lie back to back");
        pool_bodies += body_len;
        types += @as(u64, count) + bases;
        if (types > rows.len) @panic("a pool's types leave the table");
        if (@as(u64, pools.items(.descriptors_at)[pool]) + pools.items(.descriptors_len)[pool] > body_len) @panic("a pool's descriptors leave the body");
        if (pools.items(.fault)[pool] != .none and (count != 0 or bases != 0 or pools.items(.top_level_count)[pool] != 0)) @panic("a faulted pool has rows");
        if (pools.items(.fault_at)[pool] > body_len) @panic("a fault lies outside the body");
        for (first..first + count + bases + 1) |row| {
            if (row == first + count) {
                if (pools.items(.top_level_first)[pool] != words) @panic("a top-level list does not follow the words of its descriptors");
                words += pools.items(.top_level_count)[pool];
                if (words > tables.type_word.len) @panic("a top-level list leaves the table");
            }
            if (row == first + count + bases) break;
            const end = @as(u64, rows.items(.bytes_at)[row]) + rows.items(.bytes_len)[row];
            if (rows.items(.bytes_len)[row] < lw.types.head.len or end > body_len) @panic("a descriptor leaves the body");
            if (rows.items(.body_end)[row] < rows.items(.bytes_at)[row] + lw.types.head.len or rows.items(.body_end)[row] > end) @panic("a body end leaves its descriptor");
            const label_end = @as(u64, rows.items(.label_at)[row]) + rows.items(.label_len)[row];
            if (rows.items(.label_at)[row] < rows.items(.body_end)[row] or label_end > end) @panic("a label leaves its descriptor");
            if (rows.items(.words_first)[row] != words) @panic("the type words do not lie back to back");
            words += rows.items(.words_count)[row];
            if (rows.items(.texts_first)[row] != texts) @panic("the type texts do not lie back to back");
            const texts_count = rows.items(.texts_count)[row];
            if (texts + texts_count > tables.type_text.len) @panic("a descriptor's texts leave the table");
            for (tables.type_text.items(.text_at)[@intCast(texts)..][0..texts_count], tables.type_text.items(.text_len)[@intCast(texts)..][0..texts_count]) |at, len| {
                if (at < rows.items(.bytes_at)[row] or @as(u64, at) + len > end) @panic("a type text leaves its descriptor");
            }
            texts += texts_count;
            const base = @backingInt(rows.items(.base)[row]);
            if ((rows.items(.shape)[row] == .typedef) != (base >= 0)) @panic("a base does not follow its typedef");
            if (base >= 0 and (base <= row or base < first + count or base >= first + count + bases)) @panic("a base leaves the rows of its pool");
        }
    }
    const maps = tables.type_map;
    var entries: u64 = 0;
    var map_bodies: u64 = 0;
    for (0..maps.len) |map| {
        const section = @backingInt(maps.items(.section)[map]);
        if (section >= tables.section.len) @panic("a type map names no section");
        const body_len: u64 = tables.section.items(.body_len)[section];
        map_bodies += body_len;
        const count = maps.items(.entries_count)[map];
        if (maps.items(.entries_first)[map] != entries) @panic("the entries of the type maps do not lie back to back");
        entries += count;
        if (entries > tables.type_map_entry.len) @panic("a map's entries leave the table");
        if (maps.items(.fault_at)[map] > body_len) @panic("a map fault lies outside the body");
        const faulted = maps.items(.fault)[map] != .none;
        if (faulted and (count != 0 or maps.items(.index_shift)[map] != 0)) @panic("a faulted map has entries");
        const pool = @backingInt(maps.items(.pool)[map]);
        if ((pool >= 0) != (maps.items(.form)[map] == .inlined)) @panic("a map's pool does not follow its form");
        if (pool < 0) {
            bodies += body_len;
            continue;
        }
        if (pool >= pools.len or @backingInt(pools.items(.section)[@intCast(pool)]) != section or pools.items(.frame)[@intCast(pool)] != .inline_run) @panic("a map's pool is not the run of its section");
        if (faulted) continue;
        for (tables.type_map_entry.items(.type_index)[maps.items(.entries_first)[map]..][0..count]) |index| {
            if (index >= pools.items(.types_count)[@intCast(pool)]) @panic("an entry names no inline descriptor");
        }
    }
    if (entries != tables.type_map_entry.len) @panic("the maps do not account for every entry");
    if (entries > map_bodies / lw.tables.min_packed_word_bytes) @panic("the map entries outgrow their bodies");
    const heaps = tables.type_heap;
    for (0..heaps.len) |heap| {
        const section = @backingInt(heaps.items(.section)[heap]);
        if (section >= tables.section.len) @panic("a data-type heap table names no section");
        const body_len: u64 = tables.section.items(.body_len)[section];
        if (heaps.items(.fault_at)[heap] > body_len) @panic("a heap table fault lies outside the body");
        const pool = @backingInt(heaps.items(.pool)[heap]);
        if ((pool >= 0) != (heaps.items(.form)[heap] == .inlined)) @panic("a heap table's pool does not follow its form");
        if (pool < 0) {
            bodies += body_len;
            continue;
        }
        if (pool >= pools.len or @backingInt(pools.items(.section)[@intCast(pool)]) != section or pools.items(.frame)[@intCast(pool)] != .inline_pool) @panic("a heap table's pool is not the pool of its section");
        if (heaps.items(.fault)[heap] != .none) continue;
        const inline_types = pools.items(.types_count)[@intCast(pool)];
        for (tables.type_word.items(.value)[pools.items(.top_level_first)[@intCast(pool)]..][0..pools.items(.top_level_count)[@intCast(pool)]]) |index| {
            if (index >= inline_types) @panic("a heap entry names no inline descriptor");
        }
    }
    const spaces = tables.data_space;
    var slots: u64 = 0;
    for (0..spaces.len) |space| {
        const section = @backingInt(spaces.items(.section)[space]);
        if (section >= tables.section.len) @panic("a data space names no section");
        const body_len: u64 = tables.section.items(.body_len)[section];
        const count = spaces.items(.slots_count)[space];
        if (spaces.items(.slots_first)[space] != slots) @panic("the slots of the data spaces do not lie back to back");
        slots += count;
        if (slots > tables.data_space_slot.len) @panic("a space's slots leave the table");
        if (spaces.items(.fault_at)[space] > body_len) @panic("a space fault lies outside the body");
        const map = @backingInt(spaces.items(.map)[space]);
        const pool = @backingInt(spaces.items(.pool)[space]);
        if (map >= @as(i64, @intCast(maps.len)) or pool >= @as(i64, @intCast(pools.len))) @panic("a space's map or pool leaves its table");
        if (spaces.items(.fault)[space] != .none) {
            if (count != 0) @panic("a faulted space has slots");
            continue;
        }
        if (map < 0 or pool < 0 or count > maps.items(.entries_count)[@intCast(map)]) @panic("a space has more slots than its map has entries");
        var at: u64 = 0;
        for (tables.data_space_slot.items(.entry)[@intCast(slots - count)..][0..count], tables.data_space_slot.items(.bytes_at)[@intCast(slots - count)..][0..count], tables.data_space_slot.items(.bytes_len)[@intCast(slots - count)..][0..count]) |entry, bytes_at, bytes_len| {
            if (bytes_at < at or @as(u64, bytes_at) + bytes_len > body_len) @panic("a slot leaves its body or its order");
            at = @as(u64, bytes_at) + bytes_len;
            if (entry >= maps.items(.entries_count)[@intCast(map)]) @panic("a slot names no entry");
        }
    }
    if (slots != tables.data_space_slot.len) @panic("the spaces do not account for every slot");
    if (types != rows.len) @panic("the pools do not account for every type");
    if (words != tables.type_word.len) @panic("the types do not account for every word");
    if (texts != tables.type_text.len) @panic("the types do not account for every text");
    if (bodies > @as(u64, tables.file.len) + tables.inflated.len) @panic("the bodies decoded for types outgrow the bytes");
    const bound = 2 * pool_bodies / lw.tables.min_descriptor_bytes;
    if (rows.len > bound or tables.type_word.len > bound or tables.type_text.len > bodies) @panic("the type tables outgrow their bodies");
}

fn fuzzTypeEdits(gpa: std.mem.Allocator, random: std.Random, body: []const u8, payload: []u8) !void {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    var words: [max_spec_words]u32 = undefined;
    for (&words) |*word| word.* = if (random.boolean()) random.int(u16) else random.int(u32);
    const blob = payload[0..random.uintLessThan(usize, random_prefix)];
    random.bytes(blob);
    const spec: lw.tables.TypeSpec = .{
        .code = random.int(u8),
        .flags = random.int(u8) & ~@as(u8, lw.types.flag.label),
        .value = if (random.boolean()) random.int(u8) else random.int(u32),
        .words = random.uintLessThan(u32, max_spec_words + 1),
        .texts = random.uintLessThan(u32, max_spec_words),
        .labelled = random.uintLessThan(u32, 2),
        .trailer_len = random.uintLessThan(u32, max_spec_words),
    };
    const encoded = if (lw.types.encodeSpec(gpa, &out, spec, words[0..spec.words], blob)) true else |err| switch (err) {
        error.OutOfMemory => return err,
        else => false,
    };
    if (encoded and (out.items.len < lw.types.head.len or std.mem.readInt(u16, out.items[0..2], .big) != out.items.len)) @panic("an encoded descriptor misstates its length");
    const descriptor = if (encoded) out.items else blob;
    var edited: std.ArrayList(u8) = .empty;
    defer edited.deinit(gpa);
    const edit: lw.types.PoolEdit = switch (random.enumValue(lw.tables.TypeEdit)) {
        .append => .{ .append = descriptor },
        .replace => .{ .replace = .{ .index = random.uintLessThan(u32, max_spec_words), .descriptor = descriptor } },
        .top_level => .{ .top_level = words[0..spec.words] },
    };
    lw.types.editPool(gpa, &edited, body, edit) catch |err| switch (err) {
        error.OutOfMemory => return err,
        error.BadTypeEdit => return,
    };
    const doc = try lw.Doc.fromTypes(gpa, edited.items, .{ .frame = .pool });
    defer doc.deinit(gpa);
    checkDoc(&doc);
    const framed = lw.Doc.fromTypes(gpa, body, .{ .frame = .pool }) catch |err| switch (err) {
        error.OutOfMemory => return err,
        error.TooLarge => return,
    };
    defer framed.deinit(gpa);
    if (encoded and edit != .top_level and framed.tables.type_pool.items(.fault)[0] == .none and doc.tables.type_pool.items(.fault)[0] != .none) @panic("an encoded descriptor broke a pool that decoded");
}

fn appendBe(comptime T: type, gpa: std.mem.Allocator, list: *std.ArrayList(u8), value: T) !void {
    std.mem.writeInt(T, try list.addManyAsArray(gpa, @sizeOf(T)), value, .big);
}

fn fuzzLattice(gpa: std.mem.Allocator, random: std.Random, descriptors: *std.ArrayList(u8), scratch: *std.ArrayList(u8)) !lw.tables.DataSpaceFault {
    const count = 1 + random.uintLessThan(u16, max_lattice_types);
    descriptors.clearRetainingCapacity();
    for (0..count) |index| {
        const row: u16 = @intCast(index);
        var members: [max_lattice_members]u16 = undefined;
        for (&members) |*member| member.* = if (row + 1 == count or random.uintLessThan(u8, lattice_cycle_odds) == 0) random.uintLessThan(u16, count) else row + 1 + random.uintLessThan(u16, @min(count - row - 1, max_lattice_reach));
        try lw.types.encode(gpa, descriptors, switch (if (row + 1 == count) 1 else random.uintLessThan(u8, lattice_cluster_odds)) {
            0 => if (random.boolean()) .{ .code = .boolean } else .{ .code = .array, .body = .{ .array = .{ .dimensions = &.{lw.types.unbounded_length}, .element = members[0] } } },
            1, 2 => .{ .code = .void_type },
            else => .{ .code = .cluster, .body = .{ .cluster = members[0 .. max_lattice_members - random.uintLessThan(usize, 2)] } },
        });
    }
    var data: [max_lattice_data]u8 = undefined;
    const held = data[0..random.uintLessThan(usize, max_lattice_data + 1)];
    for (held) |*byte| byte.* = random.uintLessThan(u8, 3);

    scratch.clearRetainingCapacity();
    var loose: [4]lw.LooseSection = undefined;
    var starts: [5]u32 = undefined;
    try scratch.appendSlice(gpa, &bare_version);
    starts[1] = @intCast(scratch.items.len);
    try appendBe(u32, gpa, scratch, count);
    try scratch.appendSlice(gpa, descriptors.items);
    try appendBe(u16, gpa, scratch, 1);
    try appendBe(u16, gpa, scratch, if (random.boolean()) 0 else random.uintLessThan(u16, count));
    starts[2] = @intCast(scratch.items.len);
    try appendBe(u16, gpa, scratch, 1);
    try appendBe(u16, gpa, scratch, 1);
    try appendBe(u16, gpa, scratch, @intCast(lw.catalogue.TypeMapFlag.has_save_data.code()));
    starts[3] = @intCast(scratch.items.len);
    try scratch.appendSlice(gpa, held);
    starts[4] = @intCast(scratch.items.len);
    starts[0] = 0;
    for (&loose, [_]lw.catalogue.BlockTag{ .vers, .vctp, .tm80, .dfds }, 0..) |*section, tag, part| {
        section.* = .{ .tag = tag.word(), .index = 0, .sec_rel = 0, .stored_at = starts[part], .stored_len = starts[part + 1] - starts[part], .body_at = starts[part], .body_len = starts[part + 1] - starts[part], .compressed = 0 };
    }
    const doc = try lw.Doc.fromSections(gpa, scratch.items, &.{}, &loose, .{ .heaps = false });
    defer doc.deinit(gpa);
    checkDoc(&doc);
    const fault = doc.tables.data_space.items(.fault)[0];

    scratch.clearRetainingCapacity();
    try appendBe(u32, gpa, scratch, 1);
    try appendBe(u32, gpa, scratch, 1);
    try scratch.append(gpa, 'A');
    try scratch.appendSlice(gpa, &bare_version);
    try appendBe(u32, gpa, scratch, count);
    try scratch.appendSlice(gpa, descriptors.items);
    try appendBe(u16, gpa, scratch, 1);
    try appendBe(u16, gpa, scratch, random.uintLessThan(u16, count));
    try scratch.appendSlice(gpa, held);
    try appendBe(u32, gpa, scratch, 0);
    const version: lw.blocks.Version = .of(std.mem.readInt(u32, &bare_version, .big));
    const checked = try lw.blocks.check(gpa, .tag_store, scratch.items, version);
    if (checked.fault_at > scratch.items.len) @panic("a bare value of a lattice of types faults outside its body");
    return fault;
}

fn fuzzEmit(gpa: std.mem.Allocator, random: std.Random, doc: *const lw.Doc, payload: []u8) !void {
    var edits: [max_edits]lw.Edit = undefined;
    const sections = doc.tables.section.len;
    const count = random.uintLessThan(usize, max_edits + 1);
    for (edits[0..count]) |*edit| {
        const sec_rel = if (sections != 0 and random.uintLessThan(u8, stray_edit_odds) != 0)
            doc.tables.section.items(.sec_rel)[random.uintLessThan(usize, sections)]
        else
            random.int(u32);
        random.bytes(payload[0..random_prefix]);
        edit.* = .{ .sec_rel = sec_rel, .payload = payload[0..random.uintLessThan(usize, payload.len)], .deflate = random.boolean() };
    }
    const emitted = doc.emit(gpa, edits[0..count], .{ .realign = random.boolean() }) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return,
    };
    defer gpa.free(emitted);
    const again = lw.Doc.parse(gpa, emitted, .{ .spans = true }) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => return,
    };
    defer again.deinit(gpa);
    checkDoc(&again);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const gpa = std.heap.c_allocator;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) {
        std.debug.print("usage: lw-fuzz <directory> [rounds] [seed] [stride]\n", .{});
        return error.MissingDirectory;
    }
    const rounds = if (args.len > 2) try std.fmt.parseInt(usize, args[2], 10) else 1;
    const seed = if (args.len > 3) try std.fmt.parseInt(u64, args[3], 10) else 0;
    const stride = if (args.len > 4) try std.fmt.parseInt(usize, args[4], 10) else 1;

    var root = try std.Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    defer root.close(io);
    var files: std.ArrayList([]const u8) = .empty;
    var walker = try root.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !isVi(entry.basename)) continue;
        try files.append(arena, try entry.dir.readFileAlloc(io, entry.basename, arena, .limited(lw.container.max_file_len)));
    }
    std.mem.sort([]const u8, files.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return a.len < b.len or (a.len == b.len and std.mem.lessThan(u8, a, b));
        }
    }.lessThan);

    var state: std.Random.DefaultPrng = .init(seed);
    const random = state.random();
    var scratch: std.ArrayList(u8) = .empty;
    defer scratch.deinit(gpa);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    const payload = try gpa.alloc(u8, max_edit_payload);
    defer gpa.free(payload);
    var parsed: usize = 0;
    var refused: usize = 0;
    var walked: usize = 0;
    var opened: usize = 0;
    var only_linked_opened: usize = 0;
    var streams_compared: usize = 0;
    var both_opened: usize = 0;
    var hand_inflater: lw.codec.Zig = .init;
    var linked_inflater: lw.codec.Inflater = .init;
    defer linked_inflater.deinit();
    var hand_out: std.ArrayList(u8) = .empty;
    defer hand_out.deinit(gpa);
    var typed: usize = 0;
    var faulted: usize = 0;
    var mapped: usize = 0;
    var map_faults: usize = 0;
    var retained: usize = 0;
    var spaced: usize = 0;
    var space_faults: usize = 0;
    var blocks: usize = 0;
    var block_faults: usize = 0;
    var typed_blocks: usize = 0;
    var members: usize = 0;
    var typed_block_faults: usize = 0;
    var lattices: usize = 0;
    var lattice_overworked: usize = 0;
    var lattice_descriptors: std.ArrayList(u8) = .empty;
    defer lattice_descriptors.deinit(gpa);
    var index: usize = seed % stride;
    while (index < files.items.len) : (index += stride) {
        const file = files.items[index];
        current_file = index;
        const whole = lw.Doc.parse(gpa, file, .{}) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => continue,
        };
        defer whole.deinit(gpa);
        checkDoc(&whole);
        const whole_version: ?*const [word_len]u8 = version: {
            const row = std.mem.indexOfScalar(u32, whole.tables.section.items(.tag), lw.catalogue.BlockTag.vers.word()) orelse break :version null;
            const stored = whole.stored(@fromBackingInt(@intCast(row)));
            break :version if (stored.len >= word_len) stored[0..word_len] else null;
        };
        for (0..rounds) |round| {
            current_round = round;
            current_stage = .file;
            scratch.clearRetainingCapacity();
            try scratch.appendSlice(gpa, file);
            const member = memberOf(random, &whole);
            if (member != null and random.boolean()) {
                mutateInfo(random, scratch.items[member.?.at..][0..member.?.len]);
                members += 1;
            } else if (round % 2 == 0) mutateInfo(random, scratch.items) else mutate(random, scratch.items);
            if (round % cut_file_every == cut_file_every - 1) scratch.items.len = random.uintLessThan(usize, scratch.items.len + 1);
            if (lw.Doc.parse(gpa, scratch.items, .{ .spans = true })) |doc| {
                defer doc.deinit(gpa);
                checkDoc(&doc);
                parsed += 1;
                current_stage = .account;
                try checkAccount(gpa, &doc);
                current_stage = .emit;
                try fuzzEmit(gpa, random, &doc, payload);
            } else |err| switch (err) {
                error.OutOfMemory => return err,
                else => refused += 1,
            }

            const instances = whole.tables.instance.items(.section);
            if (instances.len != 0) {
                current_stage = .instance;
                const section = @backingInt(instances[random.uintLessThan(usize, instances.len)]);
                const at = whole.tables.section.items(.stored_at)[section];
                const len = whole.tables.section.items(.stored_len)[section];
                scratch.clearRetainingCapacity();
                try scratch.appendSlice(gpa, file);
                const instance = scratch.items[at..][0..len];
                if (random.boolean()) mutateInfo(random, instance) else mutate(random, instance);
                instance_files += 1;
                if (lw.Doc.parse(gpa, instance, .{ .spans = true })) |doc| {
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    try checkAccount(gpa, &doc);
                    instance_files_parsed += 1;
                } else |err| if (err == error.OutOfMemory) return err;
                if (lw.Doc.parse(gpa, scratch.items, .{ .spans = true })) |doc| {
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    try checkAccount(gpa, &doc);
                } else |err| if (err == error.OutOfMemory) return err;
            }

            current_stage = .lattice;
            lattices += 1;
            lattice_overworked += @intFromBool(try fuzzLattice(gpa, random, &lattice_descriptors, &scratch) == .work);

            const sections = whole.tables.section;
            for (0..sections.len) |row| {
                const body = whole.body(@fromBackingInt(@intCast(row)));
                const tag = sections.items(.tag)[row];
                if (std.mem.indexOfScalar(u32, &heap_tags, tag) != null and body.len != 0) {
                    current_stage = .heap;
                    scratch.clearRetainingCapacity();
                    try scratch.appendSlice(gpa, body);
                    mutate(random, scratch.items);
                    if (round % cut_heap_every == cut_heap_every - 1) scratch.items.len = random.uintLessThan(usize, scratch.items.len + 1);
                    const loose = [_]lw.LooseSection{.{ .tag = tag, .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = @intCast(scratch.items.len), .body_at = 0, .body_len = @intCast(scratch.items.len), .compressed = 0 }};
                    const doc = try lw.Doc.fromSections(gpa, scratch.items, &.{}, &loose, .{ .spans = true });
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    walked += 1;
                }
                if (tag == lw.catalogue.BlockTag.vctp.word() and body.len >= word_len) {
                    current_stage = .types;
                    scratch.clearRetainingCapacity();
                    try scratch.appendSlice(gpa, body);
                    mutate(random, scratch.items);
                    if (round % cut_types_every == cut_types_every - 1) scratch.items.len = random.uintLessThan(usize, scratch.items.len + 1);
                    const frame = if (random.boolean()) .pool else random.enumValue(lw.tables.TypeFrame);
                    const wild = random.uintLessThan(u8, wild_run_odds) == 0;
                    const run: lw.TypeRun = .{
                        .frame = frame,
                        .at = if (wild) random.int(u32) else lw.types.pool.descriptors,
                        .count = if (wild) random.int(u32) else std.mem.readInt(u32, body[0..word_len], .big),
                    };
                    const doc = try lw.Doc.fromTypes(gpa, scratch.items, run);
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    typed += 1;
                    try fuzzTypeEdits(gpa, random, if (random.boolean()) body else scratch.items, payload);
                    faulted += @intFromBool(doc.tables.type_pool.items(.fault)[0] != .none);
                }
                if ((tag == lw.catalogue.BlockTag.tm80.word() or tag == lw.catalogue.BlockTag.dthp.word()) and body.len != 0) {
                    current_stage = .maps;
                    scratch.clearRetainingCapacity();
                    try scratch.appendSlice(gpa, body);
                    mutate(random, scratch.items);
                    if (round % cut_maps_every == cut_maps_every - 1) scratch.items.len = random.uintLessThan(usize, scratch.items.len + 1);
                    const loose = [_]lw.LooseSection{.{ .tag = tag, .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = @intCast(scratch.items.len), .body_at = 0, .body_len = @intCast(scratch.items.len), .compressed = 0 }};
                    const doc = try lw.Doc.fromSections(gpa, scratch.items, &.{}, &loose, .{ .heaps = false });
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    mapped += 1;
                    for (doc.tables.type_map.items(.fault)) |fault| map_faults += @intFromBool(fault != .none);
                    for (doc.tables.type_heap.items(.fault)) |fault| map_faults += @intFromBool(fault != .none);
                    for (doc.tables.type_heap.items(.form)) |form| retained += @intFromBool(form == .retained);
                }
                if (lw.links.holds(tag)) {
                    current_stage = .links;
                    scratch.clearRetainingCapacity();
                    random.bytes(try scratch.addManyAsSlice(gpa, word_len));
                    if (random.boolean()) @memcpy(scratch.items[0..word_len], whole_version orelse &legacy_version);
                    try scratch.appendSlice(gpa, body);
                    if (random.uintLessThan(u8, intact_block_odds) != 0) mutate(random, scratch.items[word_len..]);
                    if (random.uintLessThan(u8, cut_block_odds) == 0) scratch.items.len = word_len + random.uintLessThan(usize, scratch.items.len - word_len + 1);
                    const len = scratch.items.len - word_len;
                    const loose = [_]lw.LooseSection{
                        .{ .tag = tag, .index = 0, .sec_rel = 0, .stored_at = word_len, .stored_len = @intCast(len), .body_at = word_len, .body_len = @intCast(len), .compressed = 0 },
                        .{ .tag = lw.catalogue.BlockTag.vers.word(), .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = word_len, .body_at = 0, .body_len = word_len, .compressed = 0 },
                    };
                    const doc = try lw.Doc.fromSections(gpa, scratch.items, &.{}, loose[0 .. @as(usize, 1) + @intFromBool(random.uintLessThan(u8, unversioned_block_odds) != 0)], .{ .heaps = false });
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                }
                if (lw.block_layouts.layoutOf(tag, body) != .none) {
                    current_stage = .blocks;
                    scratch.clearRetainingCapacity();
                    const versioned = random.uintLessThan(u8, unversioned_block_odds) != 0;
                    if (versioned) random.bytes(try scratch.addManyAsSlice(gpa, word_len));
                    if (versioned and random.boolean()) @memcpy(scratch.items[0..word_len], whole_version orelse &legacy_version);
                    const start = scratch.items.len;
                    try scratch.appendSlice(gpa, body);
                    if (random.uintLessThan(u8, grow_block_odds) == 0) random.bytes(try scratch.addManyAsSlice(gpa, 1 + random.uintLessThan(usize, max_grow)));
                    if (random.uintLessThan(u8, intact_block_odds) != 0) mutate(random, scratch.items[start..]);
                    if (random.uintLessThan(u8, cut_block_odds) == 0) scratch.items.len = start + random.uintLessThan(usize, scratch.items.len - start + 1);
                    const mutated = scratch.items[start..];
                    const layout = lw.block_layouts.layoutOf(tag, mutated);
                    blocks += 1;
                    const version: ?lw.blocks.Version = if (versioned) .of(std.mem.readInt(u32, scratch.items[0..word_len], .big)) else null;
                    block_faults += @intFromBool(!try fuzzBlock(gpa, layout, mutated, version));
                    const loose = [_]lw.LooseSection{
                        .{ .tag = tag, .index = 0, .sec_rel = 0, .stored_at = @intCast(start), .stored_len = @intCast(mutated.len), .body_at = @intCast(start), .body_len = @intCast(mutated.len), .compressed = 0 },
                        .{ .tag = lw.catalogue.BlockTag.vers.word(), .index = 0, .sec_rel = 0, .stored_at = 0, .stored_len = @intCast(start), .body_at = 0, .body_len = @intCast(start), .compressed = 0 },
                    };
                    const doc = try lw.Doc.fromSections(gpa, scratch.items, &.{}, loose[0 .. @as(usize, 1) + @intFromBool(versioned)], .{ .heaps = false });
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    const checked = try lw.blocks.check(gpa, layout, mutated, version);
                    const decoded = doc.tables.block_decode;
                    if (decoded.items(.fault)[0] != checked.fault or decoded.items(.fault_at)[0] != checked.fault_at or decoded.items(.end)[0] != checked.end) @panic("a parse and a check of one block disagree");
                    typed_blocks += @intFromBool(doc.tables.type_pool.len != 0);
                    typed_block_faults += @intFromBool(doc.tables.type_pool.len != 0 and checked.fault != .none);
                }
                if (tag == lw.catalogue.BlockTag.dfds.word()) space: {
                    current_stage = .spaces;
                    const held = std.mem.indexOfScalar(lw.tables.SectionId, whole.tables.data_space.items(.section), @fromBackingInt(@intCast(row))) orelse break :space;
                    const map = @backingInt(whole.tables.data_space.items(.map)[held]);
                    const pool = @backingInt(whole.tables.data_space.items(.pool)[held]);
                    if (map < 0) break :space;
                    var version: [word_len]u8 = undefined;
                    std.mem.writeInt(u32, &version, whole.tables.data_space.items(.version)[held], .big);
                    const pooled = pool >= 0 and whole.tables.type_pool.items(.frame)[@intCast(pool)] == .pool;
                    const parts = [_][]const u8{
                        &version,
                        if (pooled) whole.body(whole.tables.type_pool.items(.section)[@intCast(pool)]) else &.{},
                        whole.body(whole.tables.type_map.items(.section)[@intCast(map)]),
                        body,
                    };
                    const tags = [_]lw.catalogue.BlockTag{ .vers, .vctp, .tm80, .dfds };
                    const target = if (random.uintLessThan(u8, space_context_odds) == 0) random.uintLessThan(usize, parts.len) else parts.len - 1;
                    var loose: [parts.len]lw.LooseSection = undefined;
                    scratch.clearRetainingCapacity();
                    for (parts, tags, &loose, 0..) |part, part_tag, *section, part_index| {
                        const start = scratch.items.len;
                        try scratch.appendSlice(gpa, part);
                        if (part_index == target) {
                            mutate(random, scratch.items[start..]);
                            if (round % cut_maps_every == cut_maps_every - 1) scratch.items.len = start + random.uintLessThan(usize, part.len + 1);
                        }
                        const len = scratch.items.len - start;
                        section.* = .{ .tag = if (part_index == 1 and !pooled) 0 else part_tag.word(), .index = 0, .sec_rel = 0, .stored_at = @intCast(start), .stored_len = @intCast(len), .body_at = @intCast(start), .body_len = @intCast(len), .compressed = 0 };
                    }
                    const doc = try lw.Doc.fromSections(gpa, scratch.items, &.{}, &loose, .{ .heaps = false });
                    defer doc.deinit(gpa);
                    checkDoc(&doc);
                    spaced += 1;
                    for (doc.tables.data_space.items(.fault)) |fault| space_faults += @intFromBool(fault != .none);
                }
                if (sections.items(.compressed)[row] != 0) {
                    current_stage = .stream;
                    const stored = whole.stored(@fromBackingInt(@intCast(row)));
                    scratch.clearRetainingCapacity();
                    try scratch.appendSlice(gpa, stored);
                    mutate(random, scratch.items[lw.inflate.envelope.header_len + lw.inflate.envelope.stream_at ..]);
                    if (round % cut_stream_every == 0) scratch.items.len = random.uintLessThan(usize, scratch.items.len + 1);
                    try out.resize(gpa, body.len);
                    try hand_out.resize(gpa, body.len);
                    if (try lw.inflate.inflateInto(scratch.items, out.items)) |len| {
                        opened += 1;
                        var reference: std.Io.Reader = .fixed(scratch.items[lw.inflate.envelope.stream_at + lw.inflate.envelope.header_len ..]);
                        var decompress: std.compress.flate.Decompress = .init(&reference, .raw, &.{});
                        var sink: std.Io.Writer.Allocating = .init(gpa);
                        defer sink.deinit();
                        const reference_len = decompress.reader.streamRemaining(&sink.writer) catch sink.written().len;
                        if (reference_len < len or !std.mem.eql(u8, sink.written()[0..len], out.items[0..len])) @panic("the inflaters disagree");
                    }
                    if (lw.codec.selected != .zig and scratch.items.len >= lw.inflate.envelope.stream_at + lw.inflate.envelope.header_len) {
                        const deflated = scratch.items[lw.inflate.envelope.stream_at + lw.inflate.envelope.header_len ..];
                        try hand_out.resize(gpa, body.len);
                        const linked = try linked_inflater.inflate(.raw, deflated, out.items);
                        const hand = try hand_inflater.inflate(.raw, deflated, hand_out.items);
                        streams_compared += 1;
                        if (hand) |inflated| {
                            const same = if (linked) |other| other.len == inflated.len and other.consumed == inflated.consumed and std.mem.eql(u8, out.items[0..inflated.len], hand_out.items[0..inflated.len]) else false;
                            if (!same) @panic("the linked codec does not inflate a stream as the Zig decoder does");
                            both_opened += 1;
                        } else if (linked != null) {
                            if (lw.codec.selected != .libdeflate) @panic("the linked codec inflates a stream the Zig decoder refuses");
                            only_linked_opened += 1;
                        }
                    }
                }
            }
        }
    }
    std.debug.print("codec={t} streams_compared={d} streams_both_opened={d} streams_only_codec_opened={d}\n", .{ lw.codec.selected, streams_compared, both_opened, only_linked_opened });
    std.debug.print("files={d} parsed={d} refused={d} heaps_walked={d} streams_opened={d} type_runs={d} type_runs_faulted={d} type_maps={d} type_maps_faulted={d} type_heaps_retained={d} data_spaces={d} data_spaces_faulted={d} blocks={d} blocks_faulted={d} blocks_typed={d} blocks_typed_faulted={d} members_mutated={d} lattices={d} lattices_overworked={d} pictures_counted={d} pictures_inflated={d} links_checked={d} links_stopped={d} link_entries={d} instances_paired={d} code_located={d} sections_accounted={d} instance_files={d} instance_files_parsed={d}\n", .{ files.items.len, parsed, refused, walked, opened, typed, faulted, mapped, map_faults, retained, spaced, space_faults, blocks, block_faults, typed_blocks, typed_block_faults, members, lattices, lattice_overworked, pictures_counted, pictures_inflated, links_checked, links_stopped, link_entries, instances_paired, code_located, accounted, instance_files, instance_files_parsed });
}
