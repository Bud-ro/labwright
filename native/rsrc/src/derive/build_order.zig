//! DRAFT: Builds the derived tables of a document whose stored tables are filled, in the order their inputs
//! require: the tables of its inner documents first, then each `Step` in the order it is declared.

const cat = @import("../catalog/classes.zig");
const constants_file = @import("constants.zig");
const coverage = @import("coverage.zig");
const diagram = @import("diagram.zig");
const extents = @import("../container/extents.zig");
const lw = @import("../labwright_rsrc.zig");
const ObjectGraph = @import("ObjectGraph.zig");
const objects_file = @import("objects.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const type_view = @import("type_view.zig");
const utf8_text = @import("utf8_text.zig");
const Doc = lw.Doc;

/// DRAFT: Why building fails: `error.OutOfMemory`, `error.TooLarge` when a table or the pool would pass
/// 4 GiB, or `error.Damaged` when the stored tables do not describe a file.
pub const Error = error{ OutOfMemory, TooLarge, Damaged };

/// DRAFT: One step of building a document's derived tables, in the order the steps run.
pub const Step = enum {
    /// DRAFT: `Table.object` and `Table.reference`, and the texts packed into number records
    objects,
    /// DRAFT: the object graph that `diagram` and `read_defaults` read
    object_graph,
    /// DRAFT: the tables that read the object graph: links, summary, texts, structures, constants, nodes,
    /// terminals, wires, controls and `Table.draw`
    diagram,
    /// DRAFT: the default values the constants read, which `coverage` and `undecoded` count as read
    read_defaults,
    type_views,
    utf8_text,
    extents,
    coverage,
    undecoded,
};

/// DRAFT: Builds every derived table of `doc` and of its inner documents. `watch` is void, or a pointer
/// whose `begin(step)` and `end(step)` are called around each step of each document.
pub fn all(doc: *Doc, watch: anytype) Error!void {
    const gpa = doc.gpa;
    for (doc.inners) |inner| try all(inner, watch);
    const packed_texts = try timed(watch, .objects, objects, .{doc});
    defer gpa.free(packed_texts);
    const read = read: {
        const graph = try timed(watch, .object_graph, ObjectGraph.create, .{ doc, packed_texts });
        defer ObjectGraph.destroy(graph);
        try timed(watch, .diagram, diagramTables, .{ doc, graph });
        break :read try timed(watch, .read_defaults, readDefaults, .{graph});
    };
    defer gpa.free(read);
    try timed(watch, .type_views, typeViews, .{doc});
    try timed(watch, .utf8_text, utf8Text, .{doc});
    try timed(watch, .extents, extentRows, .{doc});
    try timed(watch, .coverage, coverageRows, .{ doc, read });
    try timed(watch, .undecoded, undecoded, .{ doc, read });
    doc.pool_bytes.shrinkAndFree(gpa, doc.pool_bytes.items.len);
}

fn timed(watch: anytype, comptime step: Step, comptime f: anytype, args: anytype) @typeInfo(@TypeOf(f)).@"fn".return_type.? {
    if (@TypeOf(watch) != void) watch.begin(step);
    defer if (@TypeOf(watch) != void) watch.end(step);
    return @call(.auto, f, args);
}

fn put(doc: *Doc, R: type, rows: []R) void {
    doc.tables[comptime R.meta.table.id()] = storage.block(R, rows);
}

fn addToPool(doc: *Doc, bytes: []const u8) error{OutOfMemory}!void {
    try doc.pool_bytes.appendSlice(doc.gpa, bytes);
}

fn objects(doc: *Doc) Error![]storage.PackedText {
    const gpa = doc.gpa;
    const result = try objects_file.compute(doc);
    put(doc, lw.Object, result.objects);
    put(doc, lw.Reference, result.references);
    defer gpa.free(result.packed_bytes);
    errdefer gpa.free(result.packed_texts);
    try addToPool(doc, result.packed_bytes);
    return result.packed_texts;
}

fn diagramTables(doc: *Doc, graph: *const ObjectGraph) Error!void {
    var result = try diagram.compute(graph);
    for (&doc.tables, &result.tables) |*t, *b| if (b.*) |rows| {
        t.* = rows;
        b.* = null;
    };
}

fn readDefaults(graph: *const ObjectGraph) Error![]u32 {
    const any = for (storage.held(graph.doc, lw.Record)) |r| {
        if (cat.attributeId(r.id) == .defaultData and r.shape == .bytes) break true;
    } else false;
    if (!any) return graph.doc.gpa.alloc(u32, 0);
    return constants_file.readDefaults(graph);
}

fn typeViews(doc: *Doc) Error!void {
    const built = try type_view.build(doc);
    put(doc, lw.TypeView, built.views);
    put(doc, lw.TypeMember, built.members);
}

fn utf8Text(doc: *Doc) Error!void {
    const gpa = doc.gpa;
    const s = storage.held(doc, lw.Summary);
    const e: lw.Summary.TextEncoding = if (s.len == 0) .windows_1252 else s[0].text_encoding;
    const built = try utf8_text.build(doc, &doc.tables, e);
    put(doc, lw.Utf8Text, built.rows);
    defer gpa.free(built.bytes);
    try addToPool(doc, built.bytes);
}

fn extentRows(doc: *Doc) Error!void {
    put(doc, lw.Extent, try extents.extents(doc));
}

fn coverageRows(doc: *Doc, read: []const u32) Error!void {
    const gpa = doc.gpa;
    const lengths = try extents.bodyLengths(doc);
    defer gpa.free(lengths);
    put(doc, lw.Coverage, try coverage.build(doc, lengths, read));
}

fn undecoded(doc: *Doc, read: []const u32) Error!void {
    const gpa = doc.gpa;
    const records = storage.held(doc, lw.Record);
    const value_field = schema.field(lw.Record, .value);
    var out: std.ArrayList(lw.UndecodedRange) = .empty;
    defer out.deinit(gpa);
    var section: ?lw.fields.Ref(lw.Section) = null;
    for (storage.held(doc, lw.Extent)) |e| {
        if (e.table == .section and e.field_index == .none) section = .of(e.row.index());
        const field = e.field_index.value() orelse continue;
        if (e.len == 0) continue;
        const why: lw.UndecodedRange.Why = if (schema.describe(e.table).fields[field].type == .undecoded)
            .field
        else if (e.table == .record and field == value_field and e.row.index() < records.len)
            coverage.unreadWhy(e.row.at(records), read) orelse continue
        else
            continue;
        try out.append(gpa, .{ .at = e.at, .len = e.len, .section = section.?, .table = e.table, .why = why, .row = e.row });
    }
    put(doc, lw.UndecodedRange, try out.toOwnedSlice(gpa));
}
