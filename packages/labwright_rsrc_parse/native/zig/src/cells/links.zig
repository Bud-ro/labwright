const std = @import("std");
const lw = @import("labwright_rsrc");
const store_file = @import("store.zig");
const record = @import("record.zig");
const Cell = store_file.Cell;
const Word = store_file.Word;
const Builder = record.Builder;
const DecodeError = record.DecodeError;
const Kind = lw.catalogue.LinkKind;
const Tag = lw.catalogue.BlockTag;

pub fn holds(tag: u32) bool {
    return tag == Tag.livi.word() or tag == Tag.libd.word() or tag == Tag.lifp.word() or tag == Tag.lids.word();
}

pub const Version = lw.data_space.VersionWord;

const layout = struct {
    const name_at = 6;
    const count_len = 4;
    const entries_at = name_at + count_len;
    const min_len = entries_at + terminator.len();
    const first_unlibraried_major = 14;
};

const entry_head = struct {
    const version_len = 2;
    const kind_len = 4;
    const len = version_len + kind_len;
};

const limit = struct {
    const entries = 0x10000;
    const names = 4096;
    const string = 0x20000000;
    const offsets = 1 << 20;
};

const path_magic_len = 4;
const path_empty_tail = 4;
const two_word_wide = 0x8000;
const unreferenced = 0xff;

const head_word: Word = .be16;
const root_kind: Word = .be32;
const terminator: Word = .be16;
const even = 2;
const word_unit = 4;
const path_forms = [_]record.Constant{ .path0, .path1, .path2 };

pub const Outcome = enum { walked, stopped, unversioned, short };

const Gate = struct { major: u8, minor: u8 = 0, patch: u8 = 0 };

const gate = struct {
    const byte_boolean: Gate = .{ .major = 4, .minor = 5 };
    const reference_early_words: Gate = .{ .major = 6 };
    const typed_entries: Gate = .{ .major = 8 };
    const reference_late_words: Gate = .{ .major = 8 };
    const api_cache_wide_head: Gate = .{ .major = 8 };
    const instance_name: Gate = .{ .major = 8 };
    const external_basic: Gate = .{ .major = 8 };
    const heap_api_cache: Gate = .{ .major = 8, .patch = 3 };
    const external_function_basic: Gate = .{ .major = 8, .patch = 3 };
    const api_cache_word_dropped: Gate = .{ .major = 8, .patch = 4 };
    const api_cache_second_byte: Gate = .{ .major = 8, .minor = 1 };
    const save_offsets: Gate = .{ .major = 8, .minor = 2 };
    const heap_path: Gate = .{ .major = 8, .minor = 2 };
    const instance_heap: Gate = .{ .major = 8, .minor = 2 };
    const basic_tail_byte: Gate = .{ .major = 8, .minor = 5 };
    const assembly_path_only: Gate = .{ .major = 8, .minor = 5 };
    const basic_tail_word: Gate = .{ .major = 8, .minor = 6 };
    const heap_offsets_dropped: Gate = .{ .major = 8, .minor = 6 };
    const data_space_offsets: Gate = .{ .major = 8, .minor = 6 };
    const external_node_words: Gate = .{ .major = 8, .minor = 6 };
    const api_cache_third_byte: Gate = .{ .major = 9 };
    const assembly_path: Gate = .{ .major = 10 };
    const reference_extension: Gate = .{ .major = 10 };
    const external_function_flag: Gate = .{ .major = 11, .patch = 3 };
    const typed_tail: Gate = .{ .major = 12 };
    const reference_flag: Gate = .{ .major = 14 };
    const api_cache_named_paths: Gate = .{ .major = 16 };
    const api_cache_class_chain: Gate = .{ .major = 20 };
};

const gap = struct {
    const basic_tail_word = 4;
    const basic_tail_byte = 1;
    const reference_words = 12;
    const typed_tail = 4;
    const named_path_flag = 1;
    const api_cache_head = 4;
    const api_cache_wide_head = 8;
    const api_cache_word = 4;
    const api_cache_byte = 1;
    const heap_file_word = 4;
    const resource_word = 4;
    const assembly_word = 4;
    const external_io_word = 4;
    const variable_word = 4;
    const variable_block = 16;
    const external_function_pad = 2;
    const reference_extension = 36;
    const server_tail = 4;
    const instance_tail = 2;
    const external_node_words = 12;
    const external_tail = 12;
    const global_tail = 36;
    const global_heap_tail = 38;
    const activex_tail = 40;
};

const assembly_names = 4;
const variable_strings = 3;

const path_count_at = Word.be16.len();
const path_components_at = path_count_at + Word.be16.len();

fn pathHolds(body: []const u8) bool {
    if (body.len < path_components_at) return false;
    var at: usize = path_components_at;
    for (0..Word.be16.read(body[path_count_at..])) |_| {
        if (at >= body.len) return false;
        at += 1 + @as(usize, body[at]);
    }
    return at == body.len;
}

const Cursor = struct {
    b: *Builder,
    at: usize,
    end: usize,
    version: Version,

    fn from(c: *const Cursor, g: Gate) bool {
        const v = c.version;
        if (v.major != g.major) return v.major > g.major;
        if (v.minor != g.minor) return v.minor > g.minor;
        return v.patch >= g.patch;
    }

    fn room(c: *const Cursor, n: usize) DecodeError!void {
        if (n > c.end - c.at) return error.Stop;
    }

    fn skip(c: *Cursor, n: usize) DecodeError!void {
        try c.room(n);
        if (n != 0) try c.b.add(c.b.span(.@"opaque", c.at, n));
        c.at += n;
    }

    fn int(c: *Cursor, word: Word) DecodeError!u32 {
        try c.room(word.len());
        const v = try c.b.int(word, c.at);
        c.at += word.len();
        return v;
    }

    fn count(c: *Cursor, most: u32) DecodeError!struct { rule: u32, n: u32 } {
        try c.room(Word.be32.len());
        const r = try c.b.count(.be32, c.at);
        c.at += Word.be32.len();
        if (r.value > most) return error.Stop;
        return .{ .rule = r.rule, .n = r.value };
    }

    fn closeRun(c: *Cursor, rule: u32) DecodeError!void {
        try c.b.closeAdd(.list);
        c.b.point(rule, c.b.next() - 1);
    }

    fn pad(c: *Cursor, unit: u32) DecodeError!void {
        c.at = try c.b.zeros(.body, unit, 0, c.at, 0);
        if (c.at > c.end) return error.Stop;
    }

    fn name(c: *Cursor) DecodeError!void {
        try c.room(1);
        const len = c.b.body[c.at];
        try c.room(1 + @as(usize, len));
        var t = c.b.span(.text, c.at + 1, len);
        t.lead = @backingInt(store_file.Prefix.pascal);
        try c.b.add(t);
        c.at += 1 + @as(usize, len);
    }

    fn qualifiedName(c: *Cursor) DecodeError!void {
        const n = try c.count(limit.names);
        try c.b.open();
        for (0..n.n) |_| try c.name();
        try c.closeRun(n.rule);
    }

    fn sized(c: *Cursor, word: Word, kind: store_file.Kind, inclusive: bool) DecodeError!u32 {
        try c.room(word.len());
        const r = try c.b.length(word, c.at);
        const held = std.math.sub(u32, r.value, if (inclusive) @intCast(word.len()) else 0) catch return error.Stop;
        c.at += word.len();
        try c.room(held);
        try c.b.add(if (kind == .array) c.b.array(.u8, c.at, held) else c.b.span(kind, c.at, held));
        c.b.measure(r.rule, if (inclusive) r.rule else r.rule + 1, r.rule + 1);
        c.at += held;
        return held;
    }

    fn pathRecord(c: *Cursor) DecodeError!void {
        try c.room(path_magic_len);
        const form = for (path_forms) |f| {
            if (std.mem.eql(u8, c.b.body[c.at..][0..path_magic_len], f.bytes())) break f;
        } else return error.Stop;
        try c.b.constant(form, c.at);
        c.at += path_magic_len;
        try c.room(Word.be32.len());
        const held: usize = Word.be32.read(c.b.body[c.at..]);
        const fits = held <= c.end - c.at - Word.be32.len();
        const kind: store_file.Kind = if (form == .path0 and fits and pathHolds(c.b.body[c.at + Word.be32.len() ..][0..held])) .blob else .@"opaque";
        if (try c.sized(.be32, kind, false) == 0) try c.skip(path_empty_tail);
    }

    fn pascal(c: *Cursor) DecodeError!void {
        const first = c.b.next();
        const start = c.at;
        try c.name();
        c.at = try c.b.zeros(.sibling, even, first, c.at, start);
        if (c.at > c.end) return error.Stop;
    }

    fn string(c: *Cursor) DecodeError!void {
        try c.room(Word.be32.len());
        if (std.mem.readInt(u32, c.b.body[c.at..][0..4], .big) > limit.string) return error.Stop;
        _ = try c.sized(.be32, .array, false);
    }

    fn twoWord(c: *Cursor) DecodeError!void {
        if (try c.int(.be16) & two_word_wide != 0) _ = try c.int(.be16);
    }

    fn boolean(c: *Cursor) DecodeError!void {
        _ = try c.int(if (c.from(gate.byte_boolean)) .u8 else .be16);
    }

    fn offsets(c: *Cursor) DecodeError!void {
        const n = try c.count(limit.offsets);
        try c.room(@as(usize, word_unit) * n.n);
        try c.b.add(c.b.array(.be32, c.at, word_unit * n.n));
        c.b.point(n.rule, n.rule + 1);
        c.at += word_unit * n.n;
    }

    fn basic(c: *Cursor) DecodeError!void {
        try c.pad(word_unit);
        try c.qualifiedName();
        try c.pad(even);
        try c.pathRecord();
        if (c.from(gate.basic_tail_word)) try c.skip(gap.basic_tail_word) else if (c.from(gate.basic_tail_byte)) try c.skip(gap.basic_tail_byte);
    }

    fn viReference(c: *Cursor) DecodeError!void {
        const flag: u32 = if (c.from(gate.reference_flag)) try c.int(.u8) else unreferenced;
        if (flag != unreferenced) return;
        if (c.from(gate.reference_late_words)) try c.skip(gap.reference_words);
        if (c.from(gate.reference_early_words)) try c.skip(gap.reference_words);
    }

    fn typed(c: *Cursor) DecodeError!void {
        if (!c.from(gate.typed_entries)) return error.Stop;
        try c.basic();
        try c.twoWord();
        try c.viReference();
        if (c.from(gate.typed_tail)) try c.skip(gap.typed_tail);
    }

    fn offsetSave(c: *Cursor) DecodeError!void {
        try c.typed();
        if (c.from(gate.save_offsets)) try c.offsets();
    }

    fn heapToVi(c: *Cursor) DecodeError!void {
        try c.offsetSave();
        if (!c.from(gate.heap_offsets_dropped)) try c.offsets();
        if (c.from(gate.heap_path)) try c.pathRecord();
    }

    fn namedPaths(c: *Cursor, flagged: bool) DecodeError!void {
        const n = try c.count(limit.names);
        try c.b.open();
        for (0..n.n) |_| {
            try c.b.open();
            try c.qualifiedName();
            try c.pathRecord();
            if (flagged) try c.skip(gap.named_path_flag);
            try c.b.closeAdd(.record);
        }
        try c.closeRun(n.rule);
    }

    fn classChain(c: *Cursor) DecodeError!void {
        const n = try c.count(limit.names);
        try c.b.open();
        for (0..n.n) |_| {
            try c.b.open();
            try c.qualifiedName();
            try c.pathRecord();
            try c.namedPaths(false);
            try c.b.closeAdd(.record);
        }
        try c.closeRun(n.rule);
    }

    fn apiCache(c: *Cursor) DecodeError!void {
        try c.pad(word_unit);
        try c.skip(if (c.from(gate.api_cache_wide_head)) gap.api_cache_wide_head else gap.api_cache_head);
        if (!c.from(gate.api_cache_word_dropped)) try c.skip(gap.api_cache_word);
        try c.skip(gap.api_cache_byte);
        if (c.from(gate.api_cache_second_byte)) try c.skip(gap.api_cache_byte);
        if (c.from(gate.api_cache_third_byte)) try c.skip(gap.api_cache_byte);
        try c.string();
        if (c.from(gate.api_cache_named_paths)) {
            try c.namedPaths(true);
            try c.skip(gap.api_cache_byte);
        }
        if (c.from(gate.api_cache_class_chain)) try c.classChain();
    }

    fn typeDescriptors(c: *Cursor) DecodeError!void {
        const n = try c.count(limit.names);
        try c.b.open();
        for (0..n.n) |_| {
            try c.b.open();
            if (try c.sized(.be16, .@"opaque", true) < Word.be16.len()) return error.Stop;
            try c.b.closeAdd(.record);
        }
        try c.closeRun(n.rule);
        const top = try c.int(.be16);
        if (top & two_word_wide != 0) _ = try c.int(.be16);
        if (top != 0) try c.twoWord();
    }

    fn heapToFile(c: *Cursor) DecodeError!void {
        try c.basic();
        try c.string();
        try c.pad(word_unit);
        try c.skip(gap.heap_file_word);
        try c.offsets();
    }

    fn heapToResourceFile(c: *Cursor) DecodeError!void {
        try c.heapToFile();
        const n = try c.count(limit.names);
        try c.b.open();
        for (0..n.n) |_| {
            try c.b.open();
            try c.typeDescriptors();
            try c.skip(gap.resource_word);
            try c.b.closeAdd(.record);
        }
        try c.closeRun(n.rule);
    }

    fn assemblyPath(c: *Cursor) DecodeError!void {
        if (!c.from(gate.assembly_path)) return;
        try c.pad(even);
        try c.pathRecord();
    }

    fn heapToAssembly(c: *Cursor) DecodeError!void {
        try c.offsetSave();
        if (c.from(gate.assembly_path_only)) return c.assemblyPath();
        try c.skip(gap.assembly_word);
        for (0..assembly_names) |_| {
            try c.room(Word.u8.len());
            try c.skip(Word.u8.len() + @as(usize, c.b.body[c.at]));
        }
        try c.skip(gap.assembly_word);
    }

    fn externalIo(c: *Cursor, heap: bool) DecodeError!void {
        try c.basic();
        try c.string();
        try c.skip(gap.external_io_word);
        try c.string();
        if (heap) try c.offsets();
        try c.string();
        try c.boolean();
    }

    fn variable(c: *Cursor, heap: bool) DecodeError!void {
        try c.basic();
        for (0..variable_strings) |_| try c.string();
        if (heap) try c.offsets();
        try c.string();
        try c.skip(gap.variable_word);
        try c.string();
        try c.skip(gap.variable_block);
        try c.string();
        try c.skip(gap.variable_word);
    }

    fn heapApi(c: *Cursor) DecodeError!void {
        try c.basic();
        if (c.from(gate.heap_api_cache)) try c.apiCache();
        try c.pad(word_unit);
        try c.offsets();
    }

    fn compileSymbol(c: *Cursor) DecodeError!void {
        try c.string();
        try c.string();
        try c.boolean();
    }

    fn externalFunction(c: *Cursor) DecodeError!void {
        if (!c.from(gate.external_function_basic)) return c.offsetSave();
        try c.basic();
        try c.offsets();
        try c.pascal();
        try c.skip(gap.external_function_pad);
        if (c.from(gate.external_function_flag)) try c.boolean();
    }

    fn entryBody(c: *Cursor, kind: Kind) DecodeError!void {
        switch (kind) {
            .vilb, .ivov => try c.basic(),
            .iuvi => {
                if (c.from(gate.instance_heap)) try c.heapToVi() else try c.offsetSave();
                if (c.from(gate.instance_name)) try c.pascal();
            },
            .vivi => {
                try c.typed();
                if (c.from(gate.reference_extension) and try c.int(.u8) != 0) try c.skip(gap.reference_extension);
            },
            .vicc, .vipv, .vipr, .viav => try c.typed(),
            .bsvr => {
                try c.typed();
                try c.skip(gap.server_tail);
            },
            .tdcc, .pupv, .svvi => try c.heapToVi(),
            .xnvi => {
                try c.heapToVi();
                try c.string();
            },
            .viiv => {
                try c.typed();
                try c.qualifiedName();
                try c.pathRecord();
                try c.boolean();
            },
            .iuiv => {
                try c.heapToVi();
                try c.skip(gap.instance_tail);
            },
            .v2cc => {
                try c.basic();
                try c.compileSymbol();
            },
            .h2cc => {
                try c.offsetSave();
                try c.compileSymbol();
            },
            .dssv, .dsvr, .dssc, .nscr => try c.offsetSave(),
            .dsds => {
                try c.offsetSave();
                if (c.from(gate.data_space_offsets)) try c.offsets();
            },
            .dsef, .nexf => try c.externalFunction(),
            .xnxi, .xcxi, .hxci => {
                try c.offsetSave();
                if (c.from(gate.external_node_words)) try c.skip(gap.external_node_words);
            },
            .vixn, .vixc => {
                if (c.from(gate.external_basic)) try c.basic() else try c.offsetSave();
                try c.skip(gap.external_tail);
            },
            .vigv => {
                try c.typed();
                try c.skip(gap.global_tail);
            },
            .gugv => {
                try c.heapToVi();
                try c.skip(gap.global_heap_tail);
            },
            .eivr => try c.externalIo(false),
            .hper => try c.externalIo(true),
            .fppi, .ddpi, .vrpi, .tcpi, .dyom, .pnom, .drpi, .dopi => try c.heapApi(),
            .vipi, .rvpi => {
                try c.basic();
                try c.apiCache();
            },
            .rcfl => try c.heapToResourceFile(),
            .axvt, .axdt => {
                try c.offsetSave();
                try c.skip(gap.activex_tail);
            },
            .dnda, .dncl => try c.heapToAssembly(),
            .dnva, .dnvc => {
                try c.basic();
                try c.assemblyPath();
            },
            .vivr => try c.variable(false),
            .hpvr => try c.variable(true),
            _ => return error.Stop,
        }
    }

    fn entry(c: *Cursor) DecodeError!void {
        try c.b.open();
        try c.room(entry_head.len);
        try c.b.constant(.link_entry_version, c.at);
        c.at += entry_head.version_len;
        const kind = try c.int(.be32);
        try c.entryBody(@fromBackingInt(kind));
        try c.b.closeAdd(.record);
    }
};

pub const Decoded = struct { cell: Cell, outcome: Outcome };

pub const Decoder = struct {
    b: *Builder,

    fn header(d: *Decoder, version: ?Version) DecodeError!usize {
        const b = d.b;
        const body = b.body;
        const library = if (version) |v| v.major < layout.first_unlibraried_major else false;
        if (library) library: {
            const name_len: usize = body[layout.name_at];
            const words_at = layout.name_at + 1 + name_len + (name_len + 1) % even;
            if (words_at + Word.be16.len() + layout.count_len > body.len) break :library;
            const n: usize = std.mem.readInt(u16, body[words_at..][0..2], .big);
            const start = words_at + Word.be16.len() + even * n + layout.count_len;
            if (start > body.len - terminator.len()) break :library;
            const kids = b.kids.items.len;
            var c: Cursor = .{ .b = b, .at = layout.name_at, .end = body.len, .version = version.? };
            c.pascal() catch |err| switch (err) {
                error.Stop => {},
                else => |other| return other,
            };
            if (c.at != words_at) {
                b.kids.shrinkRetainingCapacity(kids);
                break :library;
            }
            const w = try b.count(.be16, c.at);
            try b.add(b.array(.be16, c.at + Word.be16.len(), even * n));
            b.point(w.rule, w.rule + 1);
            return start;
        }
        return layout.entries_at;
    }

    fn walk(d: *Decoder, version: Version, start: usize, gated: bool) DecodeError!Outcome {
        const b = d.b;
        const body = b.body;
        const end = body.len - terminator.len();
        const n = try b.count(.be32, start - layout.count_len);
        if (n.value > limit.entries) return error.Stop;
        try b.open();
        var c: Cursor = .{ .b = b, .at = start, .end = end, .version = version };
        var done: usize = 0;
        while (done < n.value) : (done += 1) {
            const at = c.at;
            const kids = b.kids.items.len;
            const frames = b.frames.items.len;
            const mark = b.store.mark();
            c.entry() catch |err| switch (err) {
                error.Stop => {
                    b.kids.shrinkRetainingCapacity(kids);
                    b.frames.shrinkRetainingCapacity(frames);
                    b.store.rollback(mark);
                    c.at = at;
                    break;
                },
                else => |other| return other,
            };
            if (gated and !try record.reproduces(b.store, b.kids.items[b.kids.items.len - 1], body[at..c.at], at)) {
                b.store.rollback(mark);
                b.kids.items[b.kids.items.len - 1] = b.span(.@"opaque", at, c.at - at);
            }
        }
        if (done == 0 and n.value != 0) return error.Stop;
        try b.closeAdd(.list);
        if (done == n.value and c.at == end) {
            b.point(n.rule, n.rule + 1);
            _ = try b.int(terminator, end);
            return .walked;
        }
        b.kids.items[b.kids.items.len - 2] = .{ .kind = .int, .lead = @backingInt(Word.be32), .a = n.value };
        try b.add(b.span(.@"opaque", c.at, body.len - c.at));
        return .stopped;
    }

    pub fn decode(d: *Decoder, version: ?Version, gated: bool) DecodeError!Decoded {
        const b = d.b;
        const body = b.body;
        if (body.len < layout.min_len) return error.Stop;
        try b.open();
        _ = try b.int(head_word, 0);
        _ = try b.int(root_kind, head_word.len());
        const v = version orelse {
            try b.add(b.span(.@"opaque", layout.name_at, body.len - layout.name_at));
            return .{ .cell = try b.close(.record), .outcome = .unversioned };
        };
        const kids = b.kids.items.len;
        const frames = b.frames.items.len;
        const mark = b.store.mark();
        const start = try d.header(v);
        const outcome = d.walk(v, start, gated) catch |err| switch (err) {
            error.Stop => retry: {
                b.kids.shrinkRetainingCapacity(kids);
                b.frames.shrinkRetainingCapacity(frames);
                b.store.rollback(mark);
                if (start == layout.entries_at) return error.Stop;
                break :retry try d.walk(v, layout.entries_at, gated);
            },
            else => |other| return other,
        };
        return .{ .cell = try b.close(.record), .outcome = outcome };
    }
};
