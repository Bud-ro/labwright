const std = @import("std");
const Allocator = std.mem.Allocator;
const blocks = @import("blocks.zig");
const builder = @import("builder.zig");
const bytes = @import("bytes.zig");
const catalogue = @import("catalogue.zig");
const data_space = @import("data_space.zig");
const t = @import("tables.zig");
const Kind = catalogue.LinkKind;
const Tag = catalogue.BlockTag;
const VersionWord = data_space.VersionWord;

pub const header = struct {
    pub const root_kind_at = 2;
    pub const name_at = 6;
    pub const count_at = 6;
    pub const count_len = 4;
    pub const entries_at = count_at + count_len;
    pub const terminator_len = 2;
    pub const min_len = entries_at + terminator_len;
    pub const first_unlibraried_major = 14;
    pub const aligned_name_to = 4;
    pub const aligned_gap = 2;
};

pub const entry = struct {
    pub const format_version = 2;
    pub const version_len = 2;
    pub const kind_len = 4;
    pub const head_len = version_len + kind_len;
};

pub const limit = struct {
    pub const entries = 0x10000;
    pub const names = 4096;
    pub const string = 0x20000000;
    pub const offsets = 1 << 20;
};

pub const path = struct {
    pub const magic_len = 4;
    pub const length_at = 4;
    pub const frame_len = 8;
    pub const min_stated = 4;
    pub const empty_tail = 4;
    pub const forms = [_]*const [magic_len]u8{ "PTH0", "PTH1", "PTH2" };
};

pub const two_word = struct {
    pub const wide = 0x8000;
};

pub const unreferenced = 0xff;

pub fn holds(tag: u32) bool {
    return tag == Tag.livi.word() or tag == Tag.libd.word() or tag == Tag.lifp.word() or tag == Tag.lids.word();
}

const Version = struct {
    major: u8,
    minor: u8,
    patch: u8,

    fn of(word: u32) Version {
        const saved: VersionWord = .of(word);
        return .{ .major = saved.major, .minor = saved.minor, .patch = saved.patch };
    }

    fn from(version: Version, major: u8, minor: u8, patch: u8) bool {
        if (version.major != major) return version.major > major;
        if (version.minor != minor) return version.minor > minor;
        return version.patch >= patch;
    }
};

const Cursor = struct {
    body: []const u8,
    at: usize,
    version: Version,
    qualified_name_at: ?usize = null,
    path_at: ?usize = null,

    const Error = error{Stop};

    fn from(c: *const Cursor, major: u8, minor: u8, patch: u8) bool {
        return c.version.from(major, minor, patch);
    }

    fn skip(c: *Cursor, count: usize) Error!void {
        if (count > c.body.len - c.at) return error.Stop;
        c.at += count;
    }

    fn u8At(c: *Cursor) Error!u8 {
        try c.skip(1);
        return c.body[c.at - 1];
    }

    fn u16At(c: *Cursor) Error!u16 {
        try c.skip(2);
        return bytes.be16(c.body, c.at - 2);
    }

    fn u32At(c: *Cursor) Error!u32 {
        try c.skip(4);
        return bytes.be32(c.body, c.at - 4);
    }

    fn counted(c: *Cursor, most: u32) Error!u32 {
        const count = try c.u32At();
        return if (count > most) error.Stop else count;
    }

    fn pad(c: *Cursor, alignment: usize) Error!void {
        const over = c.at % alignment;
        if (over != 0) try c.skip(alignment - over);
    }

    fn qualifiedName(c: *Cursor) Error!void {
        for (0..try c.counted(limit.names)) |_| try c.skip(try c.u8At());
    }

    fn pathRecord(c: *Cursor) Error!void {
        if (path.magic_len > c.body.len - c.at) return error.Stop;
        const magic = c.body[c.at..][0..path.magic_len];
        for (path.forms) |form| {
            if (std.mem.eql(u8, magic, form)) break;
        } else return error.Stop;
        try c.skip(path.magic_len);
        const stated = try c.u32At();
        try c.skip(stated);
        if (stated == 0) try c.skip(path.empty_tail);
    }

    fn pascal(c: *Cursor) Error!void {
        const len = try c.u8At();
        try c.skip(len);
        if (len % 2 == 0) try c.skip(1);
    }

    fn string(c: *Cursor) Error!void {
        try c.skip(try c.counted(limit.string));
    }

    fn twoWord(c: *Cursor) Error!void {
        if (try c.u16At() & two_word.wide != 0) _ = try c.u16At();
    }

    fn boolean(c: *Cursor) Error!void {
        try c.skip(if (c.from(4, 5, 0)) 1 else 2);
    }

    fn offsets(c: *Cursor) Error!void {
        try c.skip(@as(usize, 4) * try c.counted(limit.offsets));
    }

    fn basic(c: *Cursor) Error!void {
        try c.pad(4);
        if (c.qualified_name_at == null) c.qualified_name_at = c.at;
        try c.qualifiedName();
        try c.pad(2);
        if (c.path_at == null) c.path_at = c.at;
        try c.pathRecord();
        if (c.from(8, 6, 0)) try c.skip(4) else if (c.from(8, 5, 0)) try c.skip(1);
    }

    fn viReference(c: *Cursor) Error!void {
        const flag: u8 = if (c.from(14, 0, 0)) try c.u8At() else unreferenced;
        if (flag != unreferenced) return;
        if (c.from(8, 0, 0)) try c.skip(12);
        if (c.from(6, 0, 0)) try c.skip(12);
    }

    fn typed(c: *Cursor) Error!void {
        if (!c.from(8, 0, 0)) return error.Stop;
        try c.basic();
        try c.twoWord();
        try c.viReference();
        if (c.from(12, 0, 0)) try c.skip(4);
    }

    fn offsetSave(c: *Cursor) Error!void {
        try c.typed();
        if (c.from(8, 2, 0)) try c.offsets();
    }

    fn heapToVi(c: *Cursor) Error!void {
        try c.offsetSave();
        if (!c.from(8, 6, 0)) try c.offsets();
        if (c.from(8, 2, 0)) try c.pathRecord();
    }

    fn classChain(c: *Cursor) Error!void {
        for (0..try c.counted(limit.names)) |_| {
            try c.qualifiedName();
            try c.pathRecord();
            for (0..try c.counted(limit.names)) |_| {
                try c.qualifiedName();
                try c.pathRecord();
            }
        }
    }

    fn apiCache(c: *Cursor) Error!void {
        try c.pad(4);
        try c.skip(if (c.from(8, 0, 0)) 8 else 4);
        if (!c.from(8, 0, 4)) try c.skip(4);
        try c.skip(1);
        if (c.from(8, 1, 0)) try c.skip(1);
        if (c.from(9, 0, 0)) try c.skip(1);
        try c.string();
        if (c.version.major >= 16) {
            for (0..try c.counted(limit.names)) |_| {
                try c.qualifiedName();
                try c.pathRecord();
                try c.skip(1);
            }
            try c.skip(1);
        }
        if (c.version.major >= 20) try c.classChain();
    }

    fn typeDescriptors(c: *Cursor) Error!void {
        for (0..try c.counted(limit.names)) |_| {
            const length = try c.u16At();
            if (length < 4) return error.Stop;
            try c.skip(length - 2);
        }
        const top = try c.u16At();
        if (top & two_word.wide != 0) _ = try c.u16At();
        if (top != 0) try c.twoWord();
    }

    fn heapToFile(c: *Cursor) Error!void {
        try c.basic();
        try c.string();
        try c.pad(4);
        try c.skip(4);
        try c.offsets();
    }

    fn heapToResourceFile(c: *Cursor) Error!void {
        try c.heapToFile();
        for (0..try c.counted(limit.names)) |_| {
            try c.typeDescriptors();
            try c.skip(4);
        }
    }

    fn assemblyPath(c: *Cursor) Error!void {
        if (!c.from(10, 0, 0)) return;
        try c.pad(2);
        try c.pathRecord();
    }

    fn heapToAssembly(c: *Cursor) Error!void {
        try c.offsetSave();
        if (c.from(8, 5, 0)) return c.assemblyPath();
        try c.skip(4);
        for (0..4) |_| try c.skip(try c.u8At());
        try c.skip(4);
    }

    fn externalIo(c: *Cursor, heap: bool) Error!void {
        try c.basic();
        try c.string();
        try c.skip(4);
        try c.string();
        if (heap) try c.offsets();
        try c.string();
        try c.boolean();
    }

    fn variable(c: *Cursor, heap: bool) Error!void {
        try c.basic();
        for (0..3) |_| try c.string();
        if (heap) try c.offsets();
        try c.string();
        try c.skip(4);
        try c.string();
        try c.skip(16);
        try c.string();
        try c.skip(4);
    }

    fn heapApi(c: *Cursor) Error!void {
        try c.basic();
        if (c.from(8, 0, 3)) try c.apiCache();
        try c.pad(4);
        try c.offsets();
    }

    fn compileSymbol(c: *Cursor) Error!void {
        try c.string();
        try c.string();
        try c.boolean();
    }

    fn externalFunction(c: *Cursor) Error!void {
        if (!c.from(8, 0, 3)) return c.offsetSave();
        try c.basic();
        try c.offsets();
        try c.pascal();
        try c.skip(2);
        if (c.from(11, 0, 3)) try c.boolean();
    }

    fn entryBody(c: *Cursor, kind: Kind) Error!void {
        switch (kind) {
            .vilb => try c.basic(),
            .iuvi => {
                if (c.from(8, 2, 0)) try c.heapToVi() else try c.offsetSave();
                if (c.from(8, 0, 0)) try c.pascal();
            },
            .vivi => {
                try c.typed();
                if (c.from(10, 0, 0) and try c.u8At() != 0) try c.skip(36);
            },
            .vicc, .vipv, .vipr, .viav => try c.typed(),
            .bsvr => {
                try c.typed();
                try c.skip(4);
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
                try c.skip(2);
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
                if (c.from(8, 6, 0)) try c.offsets();
            },
            .dsef, .nexf => try c.externalFunction(),
            .xnxi, .xcxi => {
                try c.offsetSave();
                if (c.from(8, 6, 0)) try c.skip(12);
            },
            .vixn, .vixc => {
                if (c.from(8, 0, 0)) try c.basic() else try c.offsetSave();
                try c.skip(12);
            },
            .vigv => {
                try c.typed();
                try c.skip(36);
            },
            .gugv => {
                try c.heapToVi();
                try c.skip(38);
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
                try c.skip(40);
            },
            .dnda => try c.heapToAssembly(),
            .dnva => {
                try c.basic();
                try c.assemblyPath();
            },
            .vivr => try c.variable(false),
            .hpvr => try c.variable(true),
            _ => return error.Stop,
        }
    }
};

pub fn pathLen(body: []const u8, at: usize) u32 {
    if (path.frame_len > body.len - at) return 0;
    const stated = bytes.be32(body, at + path.length_at);
    if (stated < path.min_stated or stated > body.len - at - path.frame_len) return 0;
    const len = path.frame_len + stated;
    return if (blocks.decode(.path, body[at..][0..len]).fault == .none) len else 0;
}

const Walked = struct {
    walk: t.LinkWalk,
    undecoded_at: usize,
};

fn walk(b: *builder.Builder, body: []const u8, version: ?Version, count: u32, start: usize) Allocator.Error!?Walked {
    const terminator = body.len - header.terminator_len;
    if (start > terminator or count > limit.entries) return null;
    if (count == 0) return if (start == terminator) .{ .walk = .walked, .undecoded_at = terminator } else null;
    const saved = version orelse return .{ .walk = .unversioned, .undecoded_at = start };
    const rows = &b.lists.link_entry;
    const first = rows.len;
    var c: Cursor = .{ .body = body, .at = start, .version = saved };
    for (0..count) |_| {
        const at = c.at;
        c.qualified_name_at = null;
        c.path_at = null;
        const kind = one(&c, terminator) orelse {
            if (rows.len == first) return null;
            return .{ .walk = .stopped, .undecoded_at = at };
        };
        const row = try builder.add(t.LinkEntry, rows, b.gpa);
        rows.set(row, .{
            .at = @intCast(at),
            .end = @intCast(c.at),
            .kind = kind,
            .qualified_name_at = @intCast(c.qualified_name_at orelse 0),
            .path_at = @intCast(c.path_at orelse 0),
            .path_len = if (c.path_at) |path_at| pathLen(body, path_at) else 0,
        });
    }
    if (c.at == terminator) return .{ .walk = .walked, .undecoded_at = terminator };
    const last = rows.items(.at)[rows.len - 1];
    builder.truncate(t.LinkEntry, rows, rows.len - 1);
    return .{ .walk = .stopped, .undecoded_at = last };
}

fn one(c: *Cursor, terminator: usize) ?u32 {
    if (entry.head_len > terminator - c.at) return null;
    if (bytes.be16(c.body, c.at) != entry.format_version) return null;
    const kind = bytes.be32(c.body, c.at + entry.version_len);
    c.at += entry.head_len;
    c.entryBody(@fromBackingInt(kind)) catch return null;
    return if (c.at > terminator) null else kind;
}

const Candidate = struct {
    start: t.LinkStart,
    at: usize,
};

fn candidates(body: []const u8, version: ?Version, out: *[3]Candidate) []const Candidate {
    var count: usize = 0;
    const name_len: usize = body[header.name_at];
    if (version) |saved| if (saved.major < header.first_unlibraried_major) {
        const words_at = header.name_at + 1 + name_len + (name_len + 1) % 2;
        if (words_at + 2 + header.count_len <= body.len) {
            out[count] = .{ .start = .library, .at = words_at + 2 + 2 * @as(usize, bytes.be16(body, words_at)) + header.count_len };
            count += 1;
        }
    };
    out[count] = .{ .start = .plain, .at = header.entries_at };
    count += 1;
    if (name_len != 0) {
        const gap_at = std.mem.alignForward(usize, header.name_at + 1 + name_len, header.aligned_name_to) + header.aligned_gap;
        if (gap_at + header.count_len <= body.len) {
            out[count] = .{ .start = .aligned, .at = gap_at + header.count_len };
            count += 1;
        }
    }
    return out[0..count];
}

pub fn decode(b: *builder.Builder, file: []const u8, section: usize, body: []const u8, governing: blocks.Governing) Allocator.Error!void {
    const entries = &b.lists.link_entry;
    var row: t.LinkInfo = .{ .section = @fromBackingInt(@intCast(section)), .entries_at = 0, .entry_count = 0, .undecoded_at = 0, .entries_first = @intCast(entries.len), .entries_count = 0, .walk = .short, .start = .plain };
    try builder.reserve(t.LinkInfo, &b.lists.link_info, b.gpa, 1);
    defer b.lists.link_info.appendAssumeCapacity(row);
    if (!b.take(file, .link_bodies, body.len)) {
        row.walk = .unread;
        return;
    }
    if (body.len < header.min_len) return;
    const word: ?u32 = switch (governing) {
        .unread => {
            row.walk = .unread;
            return;
        },
        .word => |saved| saved,
    };
    const version: ?Version = if (word) |saved| .of(saved) else null;
    var places: [3]Candidate = undefined;
    for (candidates(body, version, &places)) |place| {
        if (place.at > body.len) continue;
        const count = bytes.be32(body, place.at - header.count_len);
        const walked = try walk(b, body, version, count, place.at) orelse continue;
        row.walk = walked.walk;
        row.start = place.start;
        row.entries_at = @intCast(place.at);
        row.entry_count = count;
        row.undecoded_at = @intCast(walked.undecoded_at);
        row.entries_count = @intCast(entries.len - row.entries_first);
        return;
    }
    row.walk = .stopped;
    row.entries_at = header.entries_at;
    row.entry_count = bytes.be32(body, header.count_at);
    row.undecoded_at = header.entries_at;
}
