# labwright_rsrc

A native library that reads, writes and edits LabVIEW RSRC files (VIs, controls, libraries, menus,
and the PNG snippets that carry a VI). Its whole interface is the C header
`include/labwright_rsrc.h`: a parsed file is an immutable document of typed tables, `lw_emit` writes
the file back from the stored tables alone, and an edit makes a new document by replacing whole
tables while sharing the rest.

The header is implemented twice. `zig/` fills every table and is what the rest of this page
describes. `spark/` fills the container, heap and type tables, leaves every other section opaque
and every other derived table and catalogue empty, as the header allows; it is proved free of
run-time errors, and its heap framer and writer and its container writer are proved against one
specification of the bytes. `spark/README.md` describes it and what its proof leaves assumed. Both pass the same conformance suite, and their dumps are held
equal on the tables both fill.

For every file `lw_parse` accepts, `lw_emit(doc, LW_EMIT_INFLATED)` equals the input with every
compressed section replaced by its inflated body. Where a file departs from a rule the writer
applies, the departure is a row of `LW_T_DEVIATION`; `lw_rows(NULL, LW_T_RULE, &n)` lists the rules.

Every stored table is filled. `BDHb` and `FPHb` are heaps; `VCTP`, `TM80`, `DTHP`, `DFDS` and the
four link-info tags are typed rows; the sections whose layout is declared (texts, numbers, digests,
version and save records, fonts, type references, icons, images, pictures, compiled code, tag
stores, print settings, metafiles, text records) have their own tables in the header's region
`STORED: declared sections`. A typed section is kept only when its rows write its body back byte for
byte; a section whose body is a whole RSRC image is a nested document read with `lw_open`; every
other section is opaque. The catalogues `LW_T_TAG`, `LW_T_TYPE_CODE`, `LW_T_LINK_KIND`,
`LW_T_REFNUM_KIND`, `LW_T_MEASURE_FLAVOUR` and `LW_T_RULE` are filled, and so are `LW_T_CLASS` and
`LW_T_ATTRIBUTE`. `LW_T_ENUM` lists every value of
every enumeration of the header, and of the four the header names only in comments (`lw_rule`,
`lw_fault_reason`, `lw_link_slot`, `lw_type_map_flags`), which come from the library's own
definitions; `lw_field.values` names the enumeration an integer field holds. The texts of catalogue rows are spans into one static catalogue pool, `lw_pool(NULL, &len)`, built once on first use.

Every derived table is computed the first time `lw_rows` asks for it, once per document; emit never
reads one, and a document made by an edit computes its own. `LW_T_OBJECT` and `LW_T_REFERENCE` come
from the heap records, `LW_T_EXTENT` from a dry run of emit. An extent names a row as a whole, or one
of its fields for the rows whose fields are written one after another: the file row's header fields,
the head rows of the declared sections, fonts and metafile records; a field written twice (the image
geometry) has the extent of its first copy, and a field of no bytes has none. `LW_T_COVERAGE` gives,
per section, its inflated length and the bytes of its `LW_UNDECODED` fields, following `LW_ROWS`
fields; a nested document counts the undecoded bytes of its own sections. The tables of diagrams and panels
(`LW_T_NODE` to `LW_T_DRAW`) are computed together from the objects and references: the nodes and
their terminals, the wires with their ends and the segments a viewer draws for them, the structures
with their frames and selector ranges, the constants read by their types once the typedefs around them are removed (a path constant's text is the body of the flattened path it holds and its parts the components of that body; an array constant's elements and a cluster constant's members are rows of their own, read by their types in turn, the members in the order of the cluster type's members; a timestamp is its whole seconds since 1904 and its fraction; a refnum is the word the file holds, for the kinds of refnum that flatten to a word, and is not yet decoded for those that flatten to a name or to a class's data; a constant whose flattened bytes are all zero is held with one byte 0x00 more, and one with any other byte is held exactly; an array constant's display starts
at `first_shown`, the `arrayElementValue` attribute in the index group of its array object), the controls of the
panels, and what a viewer shows, in the order to paint it; the lists their rows own live in `LW_T_DERIVED_WORD` and
`LW_T_DERIVED_TEXT`. Every diagram has a top frame row, whose structure is `LW_NONE`, after the frames
of the structures. A wire end gives the box of what it is on (`anchor`) and the small box where it arrives
(`meets`); where the first is empty, `anchor` is `meets`, else the box of the nearest drawn bounded
object above the end. The visible wires of a diagram that share an end point or a junction of their routes, or
meet the same box, form one net; the net's type is the first type any of its wires has that is not void, else the
type of the end that drives one of its wires (any end of a wire whose driving end is not known), and it is an error net when some end is an error cluster. A net with
no type carries what such an end, or the terminal it names, carries. A wire whose type code is
untyped takes no void type from its ends. Wires not drawn form nets among the wires of their own frame. A wire's segments are its stored route placed at its ends, then moved and trimmed to meet
them: a head left slack slides onto its terminal (a primitive's measured terminal, else the point where the terminal the end names is met, when that point lies in the end's anchor), a route closed on a terminal's centre is moved to the
measured terminal of a primitive, the head of a primitive's output starts at the middle of its icon, the
far end runs onto the near face of the icon of a primitive it feeds (where it already lies inside the icon
and the route closes, one pixel on in the closing direction; where the face is the corner before it, it
keeps its own point), and an end inside a constant or structure border stops
at the furniture it meets; a route hidden entirely under nodes is dropped, an end on the far face of the icon it feeds counting as
under that icon. A two-ended route that no other placement closes, whose far end is a terminal of a primitive measured only on the axis the route closes along, closes on that coordinate at the face of the primitive's icon. A two-ended wire with no usable
route gets short legs at its ends (`LW_ROUTE_STUB`) where the route's shape and the ends' boxes and
measured terminals agree. A straight stub between a primitive's icon and a box it meets or overlaps runs from the near
edge of the low end back to the near edge of the high end, a point or a reversed run, for a viewer to
stretch to the icon's art; a stub walked to an icon, or run from a box it covers to an icon, ends at the
icon's near face even where that face lies behind where it starts or turns last, for a viewer to keep only where the art is ahead. Where a viewer meets a primitive's icon, the library takes the icon to fill its box. Each end of a wire with one
run of segments says how its drawn end was placed (`lw_end_placement`) and the step the wire takes as it arrives
there; the end of a straight or walked stub on an icon whose last run runs against its heading, and the end of a
route that closes one step on inside an icon whose near face lies behind the route's last turn, are marked
`LW_WIRE_END_BEHIND`; the ends of three-point stubs are `LW_END_STUB_BENT`, the end on the icon heading the way
the route closes. The ends of a branching wire
are `LW_END_ROUTE`; only its head has a heading. An end of a wire with one run names the segment and the point
of it that is its drawn end (`segment`, `segment_point`); of a branching wire, only the head names one, the start
of its first segment. `LW_T_DRAW` lists the drawn objects of every diagram in the order to paint them: decorations, then
the visible wires in object order, then each structure followed by its shell wraps and the glyphs on its
border, then the strips of case selector labels largest first, wire terminal squares (tunnels, then shift
registers, then the rest), other wire objects, the remaining solids largest first, the backings of labels
held by a frame or an array largest first, the arrows from labels to what they are attached to (each with the object it points at and its box: the
object's bounds, the terminal box within its nearest bounded owner, or for an array the largest chrome part that
reaches the array's bottom right corner without starting at its top left), and last
the texts of labels, selector labels and captioned objects; objects of equal rank keep depth, then file
order. An object whose parts fall in different places has one row per part (`lw_draw.part`). The panels follow, each back to front. A wire terminal's row carries the
rectangle a visible wire attaches at and the last visible wire, in object order, with an end on a box that
attaches there, and a structure glyph's row the glyph's box and the code of its picture (`glyph`, the termBMPs attribute of
the glyph's object); glyphs are given only
for drawn structures and not where a wire terminal square covers them. `LW_T_SUMMARY` (the name, the window title, the `vers` section
of id 4, the owning libraries, the root of the heap of each kind with the most bounded objects, and the code page of the
document's texts: the region code of the `vers` section of id 4 where it names a locale, else UTF-8 where the font table's
platform is macOS, else a font name that belongs to one locale, else a guess from the bytes of the section names, stored texts, type labels, text blocks, library names, font names, version texts and object labels),
`LW_T_OBJECT_TEXT`, `LW_T_LABEL` and `LW_T_TEXT_RUN` are derived tables too. The derived tables are computed in groups, each the first time one of its tables is asked for: the link names and paths (from the links alone); the type views and their members (from the type tables alone); the summary; the object texts, labels and runs; the texts as UTF-8, whose computation computes every group with a text field, and of the rest of the diagram and panel tables only the nodes, terminals and derived texts, without the wires and what a viewer draws; the structures, frames and case ranges; the constants and their dimensions, whose computation computes the texts as UTF-8 does, as their path components are rows of `LW_T_DERIVED_TEXT`; and the rest of the diagram and panel tables, whose computation also fills any group not yet computed. Each group's rows are the same whichever table asks first. `LW_T_DERIVED_TEXT` lists the components of the link paths first, then the owning libraries, then the items of the controls, then the components of the paths nodes name, then the components of the path constants, a constant before its elements. `LW_T_UTF8_TEXT` reads every distinct span of a text field of a stored or derived row that holds a byte of 0x80 or more in the summary's code page, else in Windows-1252, with the conversion tables of the WHATWG Encoding Standard indexes (`zig/tool/code_pages.zig` writes them, deflated, into `zig/src/code_pages.zig`); the code page 950 tables are the Big5 index for leads 0xA1 to 0xF9. Where a document's code page is UTF-8 and the text is valid UTF-8, `utf8` is `source`; every other `utf8` span lies past the bytes of the stored tables, in a pool that holds them and the converted texts, which `lw_pool` returns from then on; a pool it returned before stays valid while the document is held. A description inside a
tip strip object is the tip of the nearest bounded object above it; any other description of an
object without bounds is the help of the nearest bounded object above it that has none of its own.
A plot name record (opcode `0x27`) in an entry of a graph's list `0x28d` holds eight bytes, not a name, and gives no row; what they stand for is not yet decoded. The items of an enum or ring are `LW_OBJECT_TEXT_ITEM` rows of the object that holds its string table, one per item in order, an empty item included; a table whose lengths run past its record gives none.
An object's `carries` is the code of its type when that code names a kind of data (a number, an enum, a boolean, a string, a path, a cluster, an array, a refnum); else it is read from the records the object holds, strongest first: a symbol name is `function`, a path `path`, a string table `enum_u16`, a format string `i32` when its conversion is `b`, `d`, `o`, `x` or `X` and `dbl` otherwise; else it is the code of its type, whatever that names. A diagram object without a type of its own that refers to a data object takes that object's `carries` when it says a kind of data. An output terminal of a built-in function that says no kind of data itself carries what the library's catalogue says the function produces (`LW_CARRIES_CATALOGUE`); the catalogue knows one such fact: String To Byte Array (1608) produces `u8`, the kind of its elements. The shown frame of a disable structure whose selector label reads `Disabled`, letter case aside, is `LW_FRAME_DISABLED`; which of its other frames run is not yet decoded.
A primitive's `variant` holds the `objFlags` bits that select its drawn form, for the two primitives
known to have two (Read from Text File, Type Cast). `LW_T_LINK_NAME` gives each link its first qualified name (of a link that names a member of a class or library, FPPI, DDPI, VRPI, TCPI, DyOM, PNOM, DRPI, DOPI, VIPI and RVPI, the names of the member's owners; the member's tag and name are parts of their own, and what each tag stands for is not yet decoded), `LW_T_LINK_PATH` reads every path
part of every link into components, and `LW_T_PANE_SLOT` gives the connector pane slot by slot. `LW_T_TYPE_VIEW` gives each type its row with the typedefs around it removed, its array element and its members or parameters (`LW_T_TYPE_MEMBER`), each as the row of the resolved type's own pool that its type index names; a view is an error cluster when it resolves to a cluster of a boolean, a signed 32-bit integer and a string, each after its own typedefs. `lw_type_code.family` sorts each catalogued code; a code of a known shape whose family is not known (0x54, whose flavour says whether it is a timestamp, a waveform or digital data, 0x80, 0x83 and 0xf2) is `LW_FAMILY_OTHER`. An XNode of a diagram is a node of kind `LW_NODE_XNODE` whose `what` is the image of the DSIM section its `imageResID` attribute (0x08d) names; Timed Loop nodes carry the same attribute, naming a DSIM section too, and stay of kind other. The flag word of a pane slot (required, recommended or
optional) is not yet decoded: the trailer of the function type that holds it stays in `rest`. `LW_T_PRIMITIVE` and `LW_T_PRIMITIVE_TERMINAL` are
catalogues; where a wire meets a primitive is measured, not read from any file.

Compression uses libdeflate alone. Stock zlib 1.3 at level 6 reproduces every stored stream of the
corpus byte for byte, and this library deliberately does not try to.

An edit is refused under `record_form` where the framer would read the written records back as other records: a list of no items or whose first item is tagged `0xfa` that is not a short list, a list of a number then an object id (the bytes of an object header), a reference or token with an extent, and a two-byte record or close the framer reads on from (a token, a number of no bytes on id page 1 or 2, a close on page 2 or 3) followed by bytes whose second is a list tag.

## Layout

| Path | What |
|---|---|
| `include/labwright_rsrc.h` | the API and every row type |
| `schema/labwright_rsrc_schema.c` | `lw_describe`, `lw_table_count`, `lw_abi`: every table and field, in plain C11 |
| `zig/` | the full implementation in Zig, with its unit tests; `tool/code_pages.zig` writes `src/code_pages.zig` from the WHATWG index files; `graph.zig` gathers what the diagram tables read, and each table family has its own file; `src/laws/` holds its corpus laws |
| `spark/` | the implementation in SPARK, with a C shell, its layout and API tests, its proof, `compare_dumps.sh`, its corpus laws in `laws/` and `compare_laws.sh` |
| `conformance/` | a C11 suite that holds any implementation of the header to the round trip |

## Build and test

The Zig library needs Zig 0.17.1 alone: `zig build` fetches libdeflate 1.25, pinned by hash in
`zig/build.zig.zon`, compiles it into the library and installs `libdeflate.h` in `zig-out/include`.

```sh
cd zig
zig build -Doptimize=ReleaseFast   # zig-out/lib: liblabwright_rsrc.a and liblabwright_rsrc.so
zig build test
```

`-Dverify-decode` (on by default, always on in the tests) re-encodes each decoded section at parse
and keeps it opaque unless its rows write its body back byte for byte; `-Dverify-decode=false`
leaves that check to the decoders.

The conformance suite builds against the Zig library and walks a directory of files:

```sh
conformance/run.sh CORPUS_DIR               # every check, then a summary; non-zero exit on any failure
conformance/run.sh --dump FILE              # every table of one file as stable text
conformance/run.sh --parse-only CORPUS_DIR  # parse alone, timed
conformance/run.sh --derived-only CORPUS_DIR  # parse, then every derived table, timed and checked
VERIFY_DECODE=false conformance/run.sh CORPUS_DIR  # the same against a library built without the check
```

For each accepted file it checks that the inflated emission equals its own reference inflation of
the input, that parsing that emission emits it again, that the stored emission parses back to the
same inflated bytes, that an identity edit commits and emits the same bytes, and the same of every
nested document, and that every extent lies inside the emitted image, in order, each field extent
inside its row's and clear of the row's other fields, each row extent nested in
or disjoint from the others, and that every row of every derived table names rows and bytes inside its
document, that every node and wire of a diagram lies in a frame row, and that every shift register
terminal whose record has a partner on the same node is paired with it. Directories named `.git` are skipped.

`conformance/run_spark.sh` runs the same suite, with the same arguments, against the SPARK library,
which it builds first; its derived tables other than faults and extents are empty, so the counts of
frames, wires and shift registers are 0.

## Corpus laws

A corpus law is a statement that holds for every document of the corpus. Each implementation
carries its own: the Zig library 110 in `zig/src/laws/`, over every stored, derived and catalogue
table, and the SPARK library, in Ada in `spark/laws/`, the 27 of them whose tables it fills, under
the same names and statements.

```sh
cd zig && zig build laws -- CORPUS_DIR       # every law over every file and nested document
zig build laws -- --law NAME CORPUS_DIR      # one law; --show N prints its first N violations
zig build laws -- --file PATH                # one file, with no stated counts or pins applied
zig build laws -- --list                     # every law and its statement
zig build laws -- --measure CORPUS_DIR       # also print each census as a pin table
spark/laws.sh CORPUS_DIR                     # the SPARK laws, with the same options
spark/compare_laws.sh CORPUS_DIR             # both suites name the same laws, and agree on the shared ones
```

Paths given to `zig build laws` are relative to `zig/`. A law is a function over one document's
tables, registered with its name, its statement, the tables it needs and the tables it reads; it
calls `fail` with a table, a row and a message for each violation, or `count` with a key to add to
a census. For each law the run prints the documents checked, the documents violating and the
violations, then its first violations as file, row and message. A law may state the document and
violation counts it is expected to find, with the reason; the run fails when either count differs
in either direction. A census compares the distribution it counts with its pinned table and fails
on any difference. A law whose needed table has no row in any document of the run is reported not
applicable. The run fails on any violation, stated count or pin that does not hold. To add a law,
write its function in the file of its family, add its row to that file's `laws`, run it with
`--law`, and state what it finds: a census takes its pins from `--measure`. A law the SPARK library
can hold goes into `spark/laws/stored_laws.adb` too, under the same name and statement; one it
cannot is named in `Zig_Only`, which `compare_laws.sh` checks.
