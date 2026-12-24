//! DRAFT: The types that the fields of rows are declared with: references to rows and runs of them, optional values,
//! catalog keys, spans of a pool, and the fixed forms of words, booleans, padding and geometry.

const lw = @import("labwright_rsrc.zig");
const std = @import("std");
const Table = lw.Table;

/// DRAFT: A row of the table whose row struct is `R`, always present.
pub fn Ref(R: type) type {
    return enum(u32) {
        _,

        const Self = @This();
        /// DRAFT: The table the row belongs to.
        pub const table: Table = R.meta.table;
        /// DRAFT: The row struct of that table.
        pub const Row: type = R;
        /// DRAFT: Whether the reference can name no row.
        pub const nullable = false;

        /// DRAFT: The reference to row `i`.
        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(u32, @intCast(i)));
        }

        /// DRAFT: Whether it is row `i`.
        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        /// DRAFT: The row number.
        pub fn index(r: Self) u32 {
            return @backingInt(r);
        }

        /// DRAFT: The row it names among `rows`.
        pub fn at(r: Self, rows: []const R) R {
            return rows[@backingInt(r)];
        }

        /// DRAFT: The row it names among `rows`, or null when it lies past them.
        pub fn get(r: Self, rows: []const R) ?R {
            if (@backingInt(r) >= rows.len) return null;
            return rows[@backingInt(r)];
        }
    };
}

/// DRAFT: A row of the table that another field of the row names: the field `select` names as its selector.
pub const AnyRef = enum(u32) {
    _,

    /// DRAFT: The reference to row `i`.
    pub fn of(i: usize) AnyRef {
        return @fromBackingInt(@as(u32, @intCast(i)));
    }

    /// DRAFT: The row number.
    pub fn index(r: AnyRef) u32 {
        return @backingInt(r);
    }

    /// DRAFT: The row it names among `rows`, the rows of the table its selector names.
    pub fn at(r: AnyRef, rows: anytype) @TypeOf(rows[0]) {
        return rows[@backingInt(r)];
    }
};

/// DRAFT: Rows `first` up to `first + count` of the table whose row struct is `R`, owned by the row that holds the run.
pub fn Run(R: type) type {
    return extern struct {
        first: Ref(R),
        count: u32,

        const Self = @This();
        /// DRAFT: The table the rows belong to.
        pub const table: Table = R.meta.table;
        /// DRAFT: The run of no rows.
        pub const empty: Self = .{ .first = @fromBackingInt(0), .count = 0 };

        /// DRAFT: The rows among all the rows of the table.
        pub fn slice(run: Self, rows: []const R) []const R {
            return rows[@backingInt(run.first)..][0..run.count];
        }

        /// DRAFT: The rows among all the rows of the table, or null when the run passes their end.
        pub fn get(run: Self, rows: []const R) ?[]const R {
            if (@as(u64, @backingInt(run.first)) + run.count > rows.len) return null;
            return rows[@backingInt(run.first)..][0..run.count];
        }

        /// DRAFT: The reference to the `k`th row of the run.
        pub fn nth(run: Self, k: usize) Ref(R) {
            return .of(@backingInt(run.first) + k);
        }

        /// DRAFT: The row after the last.
        pub fn end(run: Self) u32 {
            return @backingInt(run.first) + run.count;
        }

        /// DRAFT: Whether row `r` is one of the run's.
        pub fn has(run: Self, r: Ref(R)) bool {
            return @backingInt(r) -% @backingInt(run.first) < run.count;
        }
    };
}

/// DRAFT: A `T` or none, held as `T` is with all ones for none: the form an `extern struct` can hold of
/// `?T`, since Zig gives a non-pointer optional no guaranteed layout. `T` is a row reference (`Ref`)
/// or an unsigned integer. `o.value()` is the `?T`, `Optional(T).from(v)` the field holding `v`.
pub fn Optional(T: type) type {
    const is_ref = @typeInfo(T) == .@"enum" and @hasDecl(T, "nullable");
    const B: type = if (is_ref) u32 else T;
    const Row: type = if (is_ref) T.Row else void;
    if (@typeInfo(B) != .int or @typeInfo(B).int.signedness != .unsigned) @compileError("Optional holds a Ref or an unsigned integer, not " ++ @typeName(T));
    return enum(B) {
        none = std.math.maxInt(B),
        _,

        const Self = @This();
        /// DRAFT: Whether the field can hold none.
        pub const nullable = true;
        /// DRAFT: The table the row belongs to, for an optional row reference.
        pub const table = if (is_ref) T.table else @as(void, {});

        /// DRAFT: The value, or null for none.
        pub fn value(o: Self) ?T {
            if (o == .none) return null;
            return if (is_ref) @fromBackingInt(@backingInt(o)) else @backingInt(o);
        }

        /// DRAFT: The field holding `v`, or none for null.
        pub fn from(v: ?T) Self {
            const x = v orelse return .none;
            return @fromBackingInt(if (is_ref) @backingInt(x) else x);
        }

        /// DRAFT: The reference to row `i`.
        pub fn of(i: usize) Self {
            return @fromBackingInt(@as(B, @intCast(i)));
        }

        /// DRAFT: Whether it is row `i`.
        pub fn is(r: Self, i: usize) bool {
            return @backingInt(r) == i;
        }

        /// DRAFT: The row number, or null for none.
        pub fn index(r: Self) ?B {
            if (r == .none) return null;
            return @backingInt(r);
        }

        /// DRAFT: The row it names among `rows`; `r` is not none.
        pub fn at(r: Self, rows: []const Row) Row {
            std.debug.assert(r != .none);
            return rows[@backingInt(r)];
        }

        /// DRAFT: The row it names among `rows`, or null when it is none or lies past them.
        pub fn get(r: Self, rows: []const Row) ?Row {
            if (@backingInt(r) >= rows.len) return null;
            return rows[@backingInt(r)];
        }
    };
}

/// DRAFT: A key of the catalog table whose row struct is `R`, held in `Backing`: an unsigned integer, or `Fourcc`.
pub fn Key(R: type, Backing: type) type {
    const Int: type = if (Backing == Fourcc) u32 else Backing;
    return enum(Int) {
        _,

        /// DRAFT: The catalog table whose key it is.
        pub const table: Table = R.meta.table;
        /// DRAFT: Whether the key is four characters.
        pub const fourcc = Backing == Fourcc;

        /// DRAFT: The key of the four characters `s`, for a key of four characters.
        pub fn of(comptime s: *const [4]u8) @This() {
            if (!fourcc) @compileError("a key of " ++ @typeName(R) ++ " is not four characters");
            return @fromBackingInt(std.mem.readInt(u32, s, .big));
        }
    };
}

/// DRAFT: Four characters held in a word, the first in the high byte.
pub const Fourcc = enum(u32) {
    _,

    /// DRAFT: The word that holds the four characters `s`.
    pub fn of(comptime s: *const [4]u8) Fourcc {
        return @fromBackingInt(std.mem.readInt(u32, s, .big));
    }

    /// DRAFT: The four characters.
    pub fn text(f: Fourcc) [4]u8 {
        var out: [4]u8 = undefined;
        std.mem.writeInt(u32, &out, @backingInt(f), .big);
        return out;
    }

    test text {
        try std.testing.expectEqualStrings("LVIN", &Fourcc.of("LVIN").text());
    }
};

/// DRAFT: A LabVIEW version held in a word: the major version as a BCD byte in bits 24 to 31, the minor in
/// bits 20 to 23, the patch in bits 16 to 19, the stage byte in bits 8 to 15 and the build byte in bits
/// 0 to 7.
pub const VersionWord = enum(u32) {
    _,

    /// DRAFT: The major version.
    pub fn major(v: VersionWord) u8 {
        const bcd: u8 = @truncate(@backingInt(v) >> 24);
        return (bcd >> 4) * 10 + (bcd & 0x0f);
    }

    /// DRAFT: The minor version.
    pub fn minor(v: VersionWord) u4 {
        return @truncate(@backingInt(v) >> 20);
    }

    /// DRAFT: The patch version.
    pub fn patch(v: VersionWord) u4 {
        return @truncate(@backingInt(v) >> 16);
    }

    /// DRAFT: The stage byte.
    pub fn stage(v: VersionWord) u8 {
        return @truncate(@backingInt(v) >> 8);
    }

    /// DRAFT: The build byte.
    pub fn build(v: VersionWord) u8 {
        return @truncate(@backingInt(v));
    }

    test build {
        const v: VersionWord = @fromBackingInt(0x2100_8007);
        try std.testing.expectEqual(7, v.build());
    }

    /// DRAFT: Whether the version is `release` or later, by major, minor and patch; the stage and build are not compared.
    pub fn atLeast(v: VersionWord, release: Release) bool {
        const r: VersionWord = @fromBackingInt(@intCast(@backingInt(release)));
        if (v.major() != r.major()) return v.major() > r.major();
        if (v.minor() != r.minor()) return v.minor() > r.minor();
        return v.patch() >= r.patch();
    }

    /// DRAFT: The stage byte of a version word.
    pub const Stage = enum(u8) {
        development = 0x20,
        alpha = 0x40,
        beta = 0x60,
        release = 0x80,
        _,
    };

    /// DRAFT: The releases at which some part of the format changes, each as the version word of its first build.
    pub const Release = enum(u32) {
        v4_5 = 0x04500000,
        v6_0 = 0x06000000,
        v8_0 = 0x08000000,
        v8_0_3 = 0x08030000,
        v8_0_4 = 0x08040000,
        v8_1 = 0x08100000,
        v8_2 = 0x08200000,
        v8_5 = 0x08500000,
        v8_6 = 0x08600000,
        v9_0 = 0x09000000,
        v10_0 = 0x10000000,
        v11_0_3 = 0x11030000,
        v12_0 = 0x12000000,
        v14_0 = 0x14000000,
        v15_0 = 0x15000000,
        v16_0 = 0x16000000,
        v20_0 = 0x20000000,
    };
};

/// DRAFT: A run of bytes in a pool: `len` bytes from offset `at`.
pub const Span = extern struct {
    at: u32,
    len: u32,

    /// DRAFT: The empty span.
    pub const empty: Span = .{ .at = 0, .len = 0 };

    /// DRAFT: The span of the same bytes as `s`, a span of any kind.
    pub fn of(s: anytype) Span {
        return .{ .at = s.at, .len = s.len };
    }

    /// DRAFT: What the bytes of a span are.
    pub const Kind = enum {
        /// DRAFT: Text as the file holds it, in the code page the document's summary names.
        text,
        /// DRAFT: Text in UTF-8.
        utf8,
        /// DRAFT: Bytes whose meaning the field states.
        bytes,
        /// DRAFT: Bytes the reader carries and writes back without decoding their structure.
        undecoded,
        /// DRAFT: Bytes whose kind is known, such as machine code, a digest or pixels, which the reader does not
        /// interpret.
        classed,
    };

    /// DRAFT: Which pool a span points into.
    pub const Pool = enum {
        /// DRAFT: The document's pool.
        document,
        /// DRAFT: The catalog pool, which does not depend on a document.
        catalog,
    };

    /// DRAFT: `len` bytes from offset `at` of a pool, holding bytes of kind `kind`.
    pub fn Typed(comptime kind: Kind, comptime pool: Pool) type {
        return extern struct {
            at: u32,
            len: u32,

            /// DRAFT: What the bytes are.
            pub const span_kind = kind;
            /// DRAFT: Which pool they lie in.
            pub const span_pool = pool;
            /// DRAFT: The empty span.
            pub const empty: @This() = .{ .at = 0, .len = 0 };

            /// DRAFT: The span of the same bytes as `s`, a span of any kind.
            pub fn of(s: anytype) @This() {
                return .{ .at = s.at, .len = s.len };
            }
        };
    }

    /// DRAFT: A text of a document in the code page of the file.
    pub const Text = Typed(.text, .document);
    /// DRAFT: A text of a document in UTF-8.
    pub const Utf8 = Typed(.utf8, .document);
    /// DRAFT: Bytes of a document whose meaning the field states.
    pub const Bytes = Typed(.bytes, .document);
    /// DRAFT: Undecoded bytes of a document.
    pub const Undecoded = Typed(.undecoded, .document);
    /// DRAFT: Classed bytes of a document.
    pub const Classed = Typed(.classed, .document);
    /// DRAFT: A text of a catalog row in UTF-8.
    pub const Catalog = Typed(.utf8, .catalog);
};

/// DRAFT: A boolean held in an unsigned integer of `T`: 0 for false, 1 for true.
pub fn Bool(T: type) type {
    return packed struct(T) {
        set: bool,
        _: @Int(.unsigned, @bitSizeOf(T) - 1) = 0,

        /// DRAFT: The integer the boolean is held in.
        pub const boolean_in = T;
    };
}

/// DRAFT: Padding that the file does not hold, and is zero.
pub fn Reserved(T: type) type {
    return enum(T) {
        zero = 0,
        _,
    };
}

/// DRAFT: A rectangle as an array: left, top, right, bottom.
pub fn Rect(T: type) type {
    return extern struct {
        left: T,
        top: T,
        right: T,
        bottom: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const CArray: type = T;
    };
}

/// DRAFT: A point as an array: x, y.
pub fn Point(T: type) type {
    return extern struct {
        x: T,
        y: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const CArray: type = T;
    };
}

/// DRAFT: A size as an array: width, height.
pub fn Size(T: type) type {
    return extern struct {
        width: T,
        height: T,

        /// DRAFT: The C header holds it as an array of its fields.
        pub const CArray: type = T;
    };
}

/// DRAFT: The colors of an object as an array: background, foreground, content, chrome; each 0x00RRGGBB
/// or none.
pub const Colors = extern struct {
    background: Optional(u32),
    foreground: Optional(u32),
    content: Optional(u32),
    chrome: Optional(u32),

    /// DRAFT: The C header holds it as an array of its fields.
    pub const CArray = Optional(u32);
};

/// DRAFT: The bits of an IEEE single-precision float.
pub const FloatBits = enum(u32) {
    _,

    /// DRAFT: The float.
    pub fn value(f: FloatBits) f32 {
        return @bitCast(@backingInt(f));
    }

    test value {
        const f: FloatBits = @fromBackingInt(0x3fc0_0000);
        try std.testing.expectEqual(1.5, f.value());
    }
};
