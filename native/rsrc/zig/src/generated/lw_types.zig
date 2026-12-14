const refs = @import("refs");

pub const Table = enum(u16) {
    /// The file as a whole; one row.
    ///
    /// Offsets, sizes, the second copy of the header and all padding are not stored: lw_emit works them
    /// out.
    ///
    /// File layout: the RSRC image starts at image_at of the bytes given to lw_parse. Its first 32 bytes
    /// are the header. The first section starts at offset 32 of the image, plus the length of the bytes of
    /// the deviation of rule LW_RULE_DATA_LEAD when there is one. The sections follow in data_order. Each
    /// is a big-endian u32 length and that many stored bytes, then the bytes of the section's deviation of
    /// rule LW_RULE_SECTION_GAP when it has one, else zero bytes up to the next offset of the image that
    /// is a multiple of 4. The info area starts where the last section's padding ends; it holds a copy of
    /// the header, the block list, the section descriptors and the name table. When lw_section.compressed
    /// is 0, a section's stored bytes are its body. When it is 1, they are a big-endian u32, the length of
    /// the body inflated, then a zlib stream (RFC 1950) that inflates to the body; that word, the stream
    /// and the padding after them are not in the LW_EMIT_FORM_INFLATED form. lw_section.compressed says
    /// which a section is: the stored bytes are not to be sniffed. Byte k of a section's body is byte at +
    /// 4 + k of the LW_EMIT_FORM_INFLATED emission, where `at` is that of the section's row extent
    /// (LW_T_EXTENT); a byte of a compressed section has no stored position of its own. A document from
    /// lw_open was parsed from its section's inflated body.
    file,
    /// One section.
    ///
    /// The rows are in the order the file lists the sections, block by block. The key is the tag and the
    /// id together: ((uint64_t)tag << 32) | (uint32_t)id.
    section,
    /// The body of a section the reader does not read.
    @"opaque",
    /// A place where the file does not hold what a rule of the format implies.
    ///
    /// lw_emit applies every rule except where a row here says otherwise, so a file that follows the rules
    /// has no rows.
    deviation,
    /// lists of numbers owned by rows of stored tables
    word,
    /// lists of texts owned by rows of stored tables
    text,
    /// One heap: the records of a block diagram or a front panel.
    heap,
    /// One record of a heap.
    ///
    /// The rows are every record of every heap, in file order. Some records open a scope that later
    /// records sit inside, which makes a heap's stream a tree. The record that closes a scope is not a
    /// row: it follows from the record that opened it.
    ///
    /// File layout: an lw_heap's body is a big-endian u32 length, then the records. A record begins with a
    /// lead byte and an id byte; its id is the lead's low two bits (the page) above the id byte. By lead:
    /// - 0x04 to 0x06: an LW_RECORD_SHAPE_NUMBER of no value bytes. - above 0x1f with a low nibble of 4 to
    /// 6: an attribute. A high nibble of 0xc makes it an LW_RECORD_SHAPE_BYTES record: its third byte is
    /// its length (or 0xff and a big-endian u16, or 0xfe and a big-endian u32), then its bytes. Any other
    /// high nibble makes it an LW_RECORD_SHAPE_NUMBER record, followed by its value, big-endian, in as
    /// many bytes as the high nibble says: 2 one, 4 two, 6 three, 8 four; 0 and 0xe none, 0xe being
    /// LW_RECORD_FLAG_ONE. - 0x10 to 0x13 whose fourth byte is an item tag: opens a scope. It is an
    /// LW_RECORD_SHAPE_OBJECT when its third byte is 2 and its items are 0xfe with the class code
    /// (big-endian u16), then 0xfd with the oid. Otherwise it is an LW_RECORD_SHAPE_LIST of as many items
    /// as its third byte says: big-endian u16 numbers after one 0xfb, or each a tag and a value (0xfd an
    /// oid; 0xfe or 0xfa a big-endian u16). - 0x14 to 0x17 whose third byte is 1 and fourth 0xfd: an
    /// LW_RECORD_SHAPE_REFERENCE, the oid after it. - 0x08 to 0x0b: closes the open scope of that page and
    /// id byte, and is no row. - any other lead up to 0x1f: an LW_RECORD_SHAPE_TOKEN of those two bytes.
    /// An oid is a big-endian u16 below 0x8000, else 0x80 0x00 and a big-endian u32. An lw_c_heap differs
    /// where lw_record_flags says.
    record,
    /// One item of a record that is a list.
    item,
    /// One pool of type descriptors.
    ///
    /// Type index i of the pool is row types_first + i of LW_T_TYPE.
    type_pool,
    /// One type descriptor.
    type,
    /// Which top-level types have a default value in the data space, and how it is stored.
    type_map,
    /// One entry of a type map.
    type_map_entry,
    /// Where the types that heap objects name begin.
    heap_type_list,
    /// The default values of a data space.
    data_space,
    /// One default value of a type-map entry, flattened by the entry's type.
    ///
    /// What an entry stores, by its flags, first match: 1. LW_TYPE_MAP_FLAG_BIT3, LW_TYPE_MAP_FLAG_BIT10
    /// or LW_TYPE_MAP_FLAG_BIT11: nothing, and it has no slot; 2. LW_TYPE_MAP_FLAG_HAS_SAVE_DATA or
    /// LW_TYPE_MAP_FLAG_WHOLE_VALUE: its whole value; 3. for a cluster entry, some of its members, end to
    /// end: with LW_TYPE_MAP_FLAG_PANEL_OPERATION member 2 (counted from 0) in a file saved before LabVIEW
    /// 10.0 and member 1 from 10.0; with LW_TYPE_MAP_FLAG_CHART_HISTORY members 1 to 3. Before LabVIEW
    /// 10.0, every control and every diagram constant names its entry by its tdOffset attribute (0x127): a
    /// place among the entries of the file's type map, counted from 0. From 10.0 none does, and most
    /// entries are blocks of the compiled data space; which control or constant such an entry belongs to
    /// is undecoded.
    data_slot,
    /// One list of the file's links.
    ///
    /// The links of a list are consecutive rows, and the lists cover LW_T_LINK in order.
    link_list,
    /// One thing the file depends on: a VI it calls, a shared library, a LabVIEW class and the like.
    ///
    /// The links of a list are consecutive rows.
    link,
    /// One piece of a link's body.
    ///
    /// The pieces of a link are in file order.
    link_part,
    /// A section made of texts.
    text_block,
    /// A section made of numbers: tables of object ids, small fixed records, counted lists.
    number_block,
    /// One record of a number block of form LW_NUMBER_FORM_RECORDS or LW_NUMBER_FORM_SCOPES.
    number_record,
    /// A section of 16-byte digests.
    ///
    /// What a digest is computed from is not established. The first digest of a BDPW section is observed
    /// to be the MD5 digest of no bytes in most files.
    digest,
    /// A version record: the version of LabVIEW that saved the file, or of a part of it.
    version,
    /// The save record: a version word, the VI's kind, its settings and its status bits.
    save_record,
    /// The revision history record.
    history,
    /// The font table that the heaps' text runs name fonts from.
    font_table,
    /// One font of a font table.
    ///
    /// File layout: the names follow the records as Pascal strings, packed in the order of the fonts that
    /// have one.
    font,
    /// A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's datalog
    /// type (FPTD).
    ///
    /// The type the CONP section names is lw_summary.connector.
    type_ref,
    /// A 32 by 32 icon of palette indices, rows top to bottom.
    icon,
    /// A data-space image.
    ///
    /// The head repeats the geometry and holds zero words; lw_emit writes those.
    image,
    /// A PNG or MNG stream.
    ///
    /// Its signature, chunk lengths and checksums are not stored.
    picture,
    /// One chunk of a picture after its header.
    picture_chunk,
    /// Compiled code for one architecture.
    ///
    /// The regions are classed as machine code and data for the architecture; the reader frames every
    /// count, offset and word around them, and does not interpret them. Integers in the file are
    /// little-endian, except `architecture`, and so are those of the imports and fixups. Offsets are from
    /// the start of the section.
    ///
    /// File layout: the header is five words, unknown_0, architecture, table_at, unknown_12 and
    /// unknown_16, and the characters "code". LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS are read for the
    /// architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose
    /// address words are 8. After the header: In LW_CODE_FORM_REGIONS: 1. unknown_24, unknown_28, an
    /// address word of zero, and the offset of the trailer as an address word; 2. `fill` zero bytes, then
    /// the regions back to back, up to table_at; 3. the fixup table: the word 0xBADEEBAD, the number of
    /// imports, the number of regions, two zero words and each region's offset; each import as its two
    /// half-words, a count and that many fixups; then each region's offset again, a count and that many
    /// fixups; 4. the trailer: the characters "CODE", trailer_unknown_4, two address words of zero, the
    /// trailer's offset again, a count of texts, and each text as a word of its length and its bytes,
    /// padded with zero bytes to a multiple of four. In LW_CODE_FORM_LISTS: 1. unknown_24 and unknown_28
    /// when unknown_12 has bit 0x100, an address word of zero, and the offset of the trailer as an address
    /// word; 2. one region, up to table_at; 3. entries, then an address word of zero; 4. pages, then
    /// `fill` zero bytes up to the trailer; 5. the trailer: the characters "CODE", trailer_unknown_4,
    /// trailer_fill zero bytes, the trailer's offset again as an address word, and, when `counted` is 1, a
    /// count of texts and the texts as in LW_CODE_FORM_REGIONS.
    code,
    /// One region of a code section: one of the regions of form LW_CODE_FORM_REGIONS, or the one region of
    /// form LW_CODE_FORM_LISTS, which lists no fixups.
    code_region,
    /// One import of a code section's fixup table: two framed half-words and the fixups listed after them.
    code_import,
    /// One fixup of an import or a region of a code section: a place in a region, and the words the table
    /// gives it.
    code_fixup,
    /// A store of name and value tags.
    tag_store,
    /// One name and value tag: a name and a flattened variant.
    tag_entry,
    /// A flattened variant: the version word of the LabVIEW version that flattened it, its own types, the
    /// value of its top-level type flattened by that type, and its attributes, each a u32-counted name and
    /// a variant.
    variant,
    /// The icon editor's document, as a VI keeps it in its tag NI_IconEditor: the bytes of a string
    /// variant after its length word, in the one form the reader frames.
    ///
    /// File layout: the version text, a carriage return and a zero byte, then a flattened object of one
    /// class level: 1. the u32 1, the count of levels; 2. the qualified name of its class: a byte that
    /// counts the bytes after it to the end of the name, each part as a Pascal string, and a zero byte;
    /// then zero bytes up to a multiple of four from the count; 3. the class version as four u16; 4. the
    /// u32 length of the object's data; 5. that data: data_unknown_0 and data_unknown_2 as u16; a path
    /// (the characters "PTH0", the u32 length of what follows, the u16 path type, a u16 count and the
    /// components as Pascal strings); the composite picture, u32-counted; a u32 count of layers and the
    /// layers, each a flattened object of the same shape whose data lw_icon_layer describes; four
    /// u32-counted texts; four u32 words; the font name, u32-counted; five bytes.
    icon_edit,
    /// One layer of an icon edit.
    ///
    /// File layout: the layer's data is unknown_0 and unknown_4 as i32, its picture, u32-counted, its
    /// name, u32-counted, then end_unknown_0, end_unknown_1 and end_unknown_2 as u16. A picture of form
    /// LW_ICON_PICTURE_FORM_PIXMAP or LW_ICON_PICTURE_FORM_MASKED is one drawing instruction: the u16
    /// opcode, the u32 length of what follows, the u32 length of the pixels, rect_top, rect_left,
    /// rect_bottom and rect_right as i16, depth as u16, picture_unknown_20 and picture_unknown_24 as u32,
    /// picture_unknown_28 as u16, the pixels and, for opcode 0x28, the mask.
    icon_layer,
    /// Print settings.
    ///
    /// Integers and floats in the file are little-endian, except unknown_40 and unknown_44.
    ///
    /// File layout: 28 zero bytes follow unknown_44, and 8 follow unknown_116.
    print,
    /// A Windows enhanced metafile.
    ///
    /// Integers in the file are little-endian.
    metafile,
    /// One record of a metafile after its header.
    ///
    /// Records of the types below are read into words and classed spans, when their sizes agree; other
    /// records keep their parameters in rest.
    ///
    /// File layout, by record type of the open specification [MS-EMF]; every word is little-endian: - 76
    /// (EMR_BITBLT) and 81 (EMR_STRETCHDIBITS), when their offsets place the bitmap right after their
    /// fixed fields: those fields (23 or 18 words, in the specification's order), the bitmap's header and
    /// color table (bitmap_info), and its pixels (bits). - 70 (EMR_COMMENT), whose data is a public
    /// comment holding a Windows metafile (identifier GDIC, comment type 0x80000001): seven words (the
    /// data size, the identifier, the comment type, three words not interpreted and the metafile's size),
    /// the metafile (windows_metafile), and the bytes that pad the record (rest). - 9, 10 and 11
    /// (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX, EMR_SETVIEWPORTEXTEX): two words. - 17 to 20, 24, 25, 37
    /// and 48 (EMR_SETMAPMODE, EMR_SETBKMODE, EMR_SETPOLYFILLMODE, EMR_SETROP2, EMR_SETTEXTCOLOR,
    /// EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE): one word. - 38 (EMR_CREATEPEN): five words. -
    /// 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the low and high
    /// halves of one word, and each entry. - 14 (EMR_EOF): the entry count, the offset 16, each palette
    /// entry and the record's size. - 75 (EMR_EXTSELECTCLIPRGN): the region's size, the mode and the
    /// region, a 32-byte header and its rectangles.
    metafile_record,
    /// A text record (a TRec section).
    text_record,
    /// A heap in the c encoding: a BDHc or FPHc section.
    ///
    /// Its records are read by the rules of lw_record, except that an object or reference holds no oid
    /// (LW_RECORD_FLAG_BARE_OID, LW_RECORD_FLAG_VOID_OID).
    ///
    /// File layout: a big-endian u32 that counts the bytes after it, the stream of records, a table of
    /// big-endian u16 values, and a big-endian u32 that gives the table's length in bytes.
    c_heap,
    /// A LabVIEW library's directory, an ADir section.
    ///
    /// File layout: big-endian u32 words, the second the characters adir, then a big-endian u32 count and
    /// that many entries.
    directory,
    /// One entry of a directory: one member of the LabVIEW library.
    ///
    /// File layout: eight big-endian u32 words and a Pascal string, then zero bytes up to a multiple of
    /// four bytes from the start of the section.
    directory_entry,
    /// Where decoding stopped, and why.
    ///
    /// A heap of a BDHc or FPHc section is framed into records (LW_T_C_HEAP), and a BDHP or FPHP heap is
    /// opaque, but no object, node, wire or control is derived from either: each such section has a fault
    /// of reason LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED.
    fault,
    /// One object of a diagram or a panel: a node, a wire, a terminal, a control, a label.
    ///
    /// The key is the oid, which is unique across both heaps of a file.
    ///
    /// Rows are in the order the heaps hold the objects. So an object's descendants are the rows after it
    /// up to `end`, and its children are found by starting at the row after it and stepping to each
    /// child's `end`. The rows of one heap ascend by `record`, so the object a record opens is found by
    /// bisection.
    object,
    /// One reference from one object to another.
    reference,
    /// Where one stored row lies in the file lw_emit writes in the LW_EMIT_FORM_INFLATED form, and where
    /// single fields of it lie.
    ///
    /// lw_file describes the container's layout and how its offsets map to the bytes given to lw_parse.
    ///
    /// Every stored row of the document has at least one extent of its own, whose field is LW_NO_FIELD. It
    /// covers all that is written for the row, the length words and padding of its parts included. A row
    /// that writes nothing, such as a code region or a number block of no bytes, has an extent of length
    /// 0. The rows of a document nested in a section are not here: the inner document's own LW_T_EXTENT
    /// places them in its own emission, which is the section's body inflated.
    ///
    /// A field extent covers the field's own bytes and nothing else: a text without its length, or the
    /// bytes of an LW_RECORD_SHAPE_BYTES record (its `value`) without the record's head. A field extent
    /// lies inside its row's extent, except for the fields of LW_T_SECTION, which lie in the info area:
    /// its tag in the entry of its block, which the block's sections share, its id in its descriptor and
    /// its name in the name table. Only the tables whose lw_table_info.placed_fields is 1 have field
    /// extents, and not for every field. These fields have no extent: 1. a field that has no bytes of its
    /// own; 2. lw_font.name, whose bytes follow the font entries of its table, outside the font's row
    /// extent; 3. the value of an LW_RECORD_SHAPE_NUMBER record, which is the last `extent` bytes of the
    /// record's row extent, big-endian.
    ///
    /// The container's own framing has no extent of its own. The extent of an LW_T_SECTION row covers its
    /// length word and its body. The padding after a section, the info area, the block list, the
    /// descriptors and the name table lie only in the extent of the LW_T_FILE row. Where a row of
    /// LW_T_DEVIATION, such as one of rule LW_RULE_SECTION_GAP, holds some of those bytes, that row has
    /// its own extent.
    ///
    /// The rows are in file order, a row before its fields. Where several extents cover the same bytes,
    /// the extent of a row comes before those of the rows it holds through runs or through row fields
    /// other than a section's; remaining ties are in table order, then row order.
    extent,
    /// One node of a diagram: a thing that data flows through.
    node,
    /// One place where a wire can attach to a node.
    terminal,
    /// One wire: the wire of one signal object.
    ///
    /// Four fields describe what it carries: `type` and `net_type` are rows of LW_T_TYPE, type_code with
    /// `dimensions` is what the wire records, and net_carries is the kind of data alone. When `type` and
    /// `net_type` are both LW_NONE, type_code with `dimensions` is all that is known of the wire's type.
    wire,
    /// One end of a wire.
    wire_end,
    /// One straight run of a wire, in diagram coordinates, as a viewer draws it: the route the file holds,
    /// moved and trimmed to meet what its ends are on.
    ///
    /// A route that is a single point is one segment whose ends are equal.
    wire_segment,
    /// One structure of a diagram: a loop, a case structure, a sequence and the like.
    structure,
    /// One frame of a structure.
    ///
    /// A frame's object has no bounds. A frame of a flat sequence lies at the bounds of its object's
    /// parent, the sequence frame that holds it.
    frame,
    /// One selector value, or range of values, that chooses a frame.
    case_range,
    /// One constant value.
    ///
    /// The rows are the constants of the diagrams, read by their types, then the default values of the
    /// controls (lw_control.default_value), then the elements and members of both.
    constant,
    /// One control or indicator of a panel; one row per data container.
    ///
    /// The members of a cluster and the elements of an array have no row: read their lw_object.type and
    /// lw_object.carries, the lw_label rows they own and their rows of LW_T_OBJECT_TEXT. A control file
    /// (LVCC) has at most one control. Where its save record has LW_VI_STATUS_FLAG_TYPEDEF, its connector
    /// (lw_summary.connector) is observed to be a typedef whose base is a type row apart from the
    /// control's type, of the same code and shape. Where the save record has neither
    /// LW_VI_STATUS_FLAG_TYPEDEF nor LW_VI_STATUS_FLAG_STRICT_TYPEDEF, the connector is observed to be the
    /// control's own type row.
    control,
    /// What a viewer paints for each diagram and each panel, in the order to paint it.
    ///
    /// A viewer that paints the rows in order needs no ordering of its own. An object has one row, unless
    /// its parts are painted at different times; then it has one row per part, each at its place in the
    /// order. An object with no row is not drawn: - the parts of a pane's part list (0xe1), its scroll
    /// bars among them, have no row, and some lie outside the pane; - the wire objects (class 0x1d) that
    /// hold the parts of a wire have no row, while the wire's signal object has one with an empty `rect`,
    /// at the place in the order where its wire is painted. Every page of a tab control has rows; which
    /// page the control shows is undecoded.
    draw,
    /// lists of numbers owned by rows of derived tables
    derived_word,
    /// lists of texts owned by rows of derived tables
    derived_text,
    /// What one link is called: its first qualified name.
    ///
    /// Row i names link i.
    link_name,
    /// One path of a link.
    ///
    /// The rows follow the links, and the paths of one link follow its parts. The first path of a link, of
    /// slot LW_LINK_SLOT_BASIC_PATH, is the file it links to. A path of slot LW_LINK_SLOT_HEAP_PATH is the
    /// file of the LabVIEW library that owns the target; it is empty when the link records none.
    ///
    /// A relative path is read from the file that holds the link: 1. Each leading empty component goes up
    /// one level, the first to the folder of that file. 2. The components after them go down from there. A
    /// path is observed to continue past a .lvclass or .llb file to a member inside it. 3. A relative path
    /// whose first component is not empty names no folder. For a link of kind IUVI or VIVI, that component
    /// is the summary name of a document nested in the linking one. For a link of kind NEXF, DSEF, DNDA or
    /// DNVA, it is the path's one component: a bare library or assembly name, such as kernel32.dll or
    /// mscorlib. A relative path in a document nested in another is observed to resolve against the outer
    /// file's path followed by the instance as a folder, and some resolve one level higher.
    link_path,
    /// What one type comes to once the rows it points at are followed.
    ///
    /// Row i describes row i of LW_T_TYPE.
    type_view,
    /// One member of a cluster or one parameter of a function, in order.
    ///
    /// The members of the view of lw_summary.connector, when that is a function type, are the slots of the
    /// connector pane.
    type_member,
    /// The file at a glance; one row.
    summary,
    /// One text of the document that holds a byte of 0x80 or more, read in the document's code page; a
    /// text that is not valid in that code page is read as Windows-1252.
    ///
    /// One row per distinct span, ascending by `source.at`, then `source.len`. The key is `source`. A text
    /// with no row is ASCII, and is its own UTF-8.
    utf8_text,
    /// How much of one section the reader decodes.
    ///
    /// One row per section, in section order.
    coverage,
    /// One text an object carries besides its label.
    ///
    /// The rows of one object are contiguous and in the order the file holds them.
    object_text,
    /// How one label is set.
    ///
    /// One row per label object.
    label,
    /// One font run of a label.
    text_run,
    /// What the reader knows of one section tag.
    tag,
    /// What the reader knows of one object class of one heap.
    class,
    /// What the reader knows of one record id, in the id space of the record's shape and flags.
    attribute,
    /// What the reader knows of one type code.
    type_code,
    /// what the reader knows of each kind of refnum type
    refnum_kind,
    /// what the reader knows of each flavor of measurement type
    measure_flavor,
    /// What the reader knows of one built-in function.
    primitive,
    /// Where a wire meets a terminal of a node drawn at one size.
    ///
    /// These rows are not read from any file: they are measurements the reader carries. The rows ascend by
    /// id, then by_class, terminal_index, width and height, so the rows of one id are found by bisection.
    primitive_terminal,
    /// What the reader knows of one rule that deviations and refusals name.
    rule_info,
    /// One value of one enumeration of this header.
    ///
    /// The table holds every enumeration except lw_table and the row enumerations (lw_section_row and the
    /// like), and holds LW_NONE, LW_NO_TABLE and LW_NO_FIELD as the enumeration lw_sentinel. The rows of
    /// one enumeration are contiguous and in declaration order, and the enumerations are in the order this
    /// header declares them.
    enum_value,

    pub const count = 86;
    pub const stored_count = 49;

    pub fn of(raw: u16) ?Table {
        return if (raw < count) @fromBackingInt(raw) else null;
    }

    pub fn id(t: Table) u16 {
        return @backingInt(t);
    }

    pub fn isStored(t: Table) bool {
        return @backingInt(t) < stored_count;
    }
};

pub const FileRow = refs.Ref(Table.file, File);
pub const SectionRow = refs.Ref(Table.section, Section);
pub const OpaqueRow = refs.Ref(Table.@"opaque", Opaque);
pub const DeviationRow = refs.Ref(Table.deviation, Deviation);
pub const WordRow = refs.Ref(Table.word, Word);
pub const TextRow = refs.Ref(Table.text, Text);
pub const HeapRow = refs.Ref(Table.heap, Heap);
pub const RecordRow = refs.Ref(Table.record, Record);
pub const ItemRow = refs.Ref(Table.item, Item);
pub const TypePoolRow = refs.Ref(Table.type_pool, TypePool);
pub const TypeRow = refs.Ref(Table.type, Type);
pub const TypeMapRow = refs.Ref(Table.type_map, TypeMap);
pub const TypeMapEntryRow = refs.Ref(Table.type_map_entry, TypeMapEntry);
pub const HeapTypeListRow = refs.Ref(Table.heap_type_list, HeapTypeList);
pub const DataSpaceRow = refs.Ref(Table.data_space, DataSpace);
pub const DataSlotRow = refs.Ref(Table.data_slot, DataSlot);
pub const LinkListRow = refs.Ref(Table.link_list, LinkList);
pub const LinkRow = refs.Ref(Table.link, Link);
pub const LinkPartRow = refs.Ref(Table.link_part, LinkPart);
pub const TextBlockRow = refs.Ref(Table.text_block, TextBlock);
pub const NumberBlockRow = refs.Ref(Table.number_block, NumberBlock);
pub const NumberRecordRow = refs.Ref(Table.number_record, NumberRecord);
pub const DigestRow = refs.Ref(Table.digest, Digest);
pub const VersionRow = refs.Ref(Table.version, Version);
pub const SaveRecordRow = refs.Ref(Table.save_record, SaveRecord);
pub const HistoryRow = refs.Ref(Table.history, History);
pub const FontTableRow = refs.Ref(Table.font_table, FontTable);
pub const FontRow = refs.Ref(Table.font, Font);
pub const TypeRefRow = refs.Ref(Table.type_ref, TypeRef);
pub const IconRow = refs.Ref(Table.icon, Icon);
pub const ImageRow = refs.Ref(Table.image, Image);
pub const PictureRow = refs.Ref(Table.picture, Picture);
pub const PictureChunkRow = refs.Ref(Table.picture_chunk, PictureChunk);
pub const CodeRow = refs.Ref(Table.code, Code);
pub const CodeRegionRow = refs.Ref(Table.code_region, CodeRegion);
pub const CodeImportRow = refs.Ref(Table.code_import, CodeImport);
pub const CodeFixupRow = refs.Ref(Table.code_fixup, CodeFixup);
pub const TagStoreRow = refs.Ref(Table.tag_store, TagStore);
pub const TagEntryRow = refs.Ref(Table.tag_entry, TagEntry);
pub const VariantRow = refs.Ref(Table.variant, Variant);
pub const IconEditRow = refs.Ref(Table.icon_edit, IconEdit);
pub const IconLayerRow = refs.Ref(Table.icon_layer, IconLayer);
pub const PrintRow = refs.Ref(Table.print, Print);
pub const MetafileRow = refs.Ref(Table.metafile, Metafile);
pub const MetafileRecordRow = refs.Ref(Table.metafile_record, MetafileRecord);
pub const TextRecordRow = refs.Ref(Table.text_record, TextRecord);
pub const CHeapRow = refs.Ref(Table.c_heap, CHeap);
pub const DirectoryRow = refs.Ref(Table.directory, Directory);
pub const DirectoryEntryRow = refs.Ref(Table.directory_entry, DirectoryEntry);
pub const FaultRow = refs.Ref(Table.fault, Fault);
pub const ObjectRow = refs.Ref(Table.object, Object);
pub const ReferenceRow = refs.Ref(Table.reference, Reference);
pub const ExtentRow = refs.Ref(Table.extent, Extent);
pub const NodeRow = refs.Ref(Table.node, Node);
pub const TerminalRow = refs.Ref(Table.terminal, Terminal);
pub const WireRow = refs.Ref(Table.wire, Wire);
pub const WireEndRow = refs.Ref(Table.wire_end, WireEnd);
pub const WireSegmentRow = refs.Ref(Table.wire_segment, WireSegment);
pub const StructureRow = refs.Ref(Table.structure, Structure);
pub const FrameRow = refs.Ref(Table.frame, Frame);
pub const CaseRangeRow = refs.Ref(Table.case_range, CaseRange);
pub const ConstantRow = refs.Ref(Table.constant, Constant);
pub const ControlRow = refs.Ref(Table.control, Control);
pub const DrawRow = refs.Ref(Table.draw, Draw);
pub const DerivedWordRow = refs.Ref(Table.derived_word, DerivedWord);
pub const DerivedTextRow = refs.Ref(Table.derived_text, DerivedText);
pub const LinkNameRow = refs.Ref(Table.link_name, LinkName);
pub const LinkPathRow = refs.Ref(Table.link_path, LinkPath);
pub const TypeViewRow = refs.Ref(Table.type_view, TypeView);
pub const TypeMemberRow = refs.Ref(Table.type_member, TypeMember);
pub const SummaryRow = refs.Ref(Table.summary, Summary);
pub const Utf8TextRow = refs.Ref(Table.utf8_text, Utf8Text);
pub const CoverageRow = refs.Ref(Table.coverage, Coverage);
pub const ObjectTextRow = refs.Ref(Table.object_text, ObjectText);
pub const LabelRow = refs.Ref(Table.label, Label);
pub const TextRunRow = refs.Ref(Table.text_run, TextRun);
pub const TagRow = refs.Ref(Table.tag, Tag);
pub const ClassRow = refs.Ref(Table.class, Class);
pub const AttributeRow = refs.Ref(Table.attribute, Attribute);
pub const TypeCodeRow = refs.Ref(Table.type_code, TypeCode);
pub const RefnumKindRow = refs.Ref(Table.refnum_kind, RefnumKind);
pub const MeasureFlavorRow = refs.Ref(Table.measure_flavor, MeasureFlavor);
pub const PrimitiveRow = refs.Ref(Table.primitive, Primitive);
pub const PrimitiveTerminalRow = refs.Ref(Table.primitive_terminal, PrimitiveTerminal);
pub const RuleInfoRow = refs.Ref(Table.rule_info, RuleInfo);
pub const EnumValueRow = refs.Ref(Table.enum_value, EnumValue);

pub const Status = enum(i32) {
    /// the call succeeded
    ok = 0,
    /// the bytes are not an RSRC file, nor a PNG image that carries one
    not_rsrc = 1,
    /// a size passes what the reader will allocate: see the function
    too_large = 2,
    /// memory ran out
    out_of_memory = 3,
    /// lw_emit: the buffer is smaller than the file, whose size *len holds
    buffer_too_small = 4,
    /// lw_edit_commit: the new tables do not describe a file, as the lw_refusal says; lw_edit_table: a
    /// table that is not stored
    invalid_edit = 5,
    /// the bytes are a PNG image that carries no RSRC file
    no_file_inside = 6,
    /// the bytes begin as an RSRC file or a PNG image but end before the end they give themselves; bytes
    /// that are a non-empty proper prefix of the six-byte RSRC magic are truncated too
    truncated = 7,
    /// the bytes begin as an RSRC file, or a PNG image that carries one, but what follows does not hold
    /// together: an offset or count points where nothing can be, or a checksum does not match.
    ///
    /// lw_emit: stored tables that do not describe a file, which no document from lw_parse or
    /// lw_edit_commit has
    damaged = 8,
    /// a null pointer where one is needed, or a value the function does not take: see the function
    bad_argument = 9,
    _,
};

pub const EmitForm = enum(i32) {
    /// compressed sections are compressed again; the bytes may differ from those parsed
    stored = 0,
    /// compressed sections, at every depth of nesting, are written inflated; the round trip and
    /// LW_T_EXTENT are stated in this form
    inflated = 1,
    _,
};

pub const Rule = enum(u16) {
    /// the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds
    header_copy = 0,
    /// the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds
    reserved_words = 1,
    /// the header's data size is the info offset less the data offset; bytes: the word the file holds
    data_size = 2,
    /// the first section of the data area starts at the data offset; bytes: what lies before it
    data_lead = 3,
    /// the file ends where the info area ends; bytes: what follows it
    trailing_bytes = 4,
    /// a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes: what
    /// follows them up to the next section or the info area
    section_gap = 5,
    /// the word at offset 8 of a section descriptor is zero; bytes: the word the file holds
    descriptor_word8 = 6,
    /// the word at offset 16 of a section descriptor is zero; bytes: the word the file holds
    descriptor_word16 = 7,
    /// a heap begins with its body length less 4; bytes: the word the file holds
    heap_length = 8,
    /// a type descriptor begins with its own length; bytes: the word the file holds, which for a base
    /// nested in a typedef exceeds its extent
    type_length = 9,
    /// a link list's entry count is the number of links it holds; bytes: the count the file holds where
    /// the walk stopped early
    link_count = 10,
    /// a link list ends with the word 3; bytes: the word the file holds
    link_terminator = 11,
    /// every row a field names lies inside its table
    row_range = 12,
    /// every span lies inside the pool
    span_range = 13,
    /// a table field names a table that can hold the row
    table_code = 14,
    /// every boolean field holds 0 or 1
    boolean = 15,
    /// LW_T_FILE has exactly one row
    file_row = 16,
    /// the sections of one tag are contiguous
    block_order = 17,
    /// data_order numbers the sections 0 to n-1
    data_order = 18,
    /// name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name
    name_order = 19,
    /// each head row belongs to exactly one section and names it back
    section_body = 20,
    /// a deviation names a row of its rule's table, with bytes of the rule's size
    deviation_target = 21,
    /// the heaps, then the c heaps, own consecutive runs of records in section order
    heap_records = 22,
    /// scopes nest, and only an unclosed scope's record lies open at the end of its heap
    record_scope = 23,
    /// a record's fields can be written as one record form
    record_form = 24,
    /// an item's kind and value fit the list that holds it
    item_form = 25,
    /// the rows of a typed section can be written as its body
    typed_form = 26,
    /// a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four per
    /// number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6,
    /// 0x10d, 0x129, 0x163 or 0x164
    c_heap_values = 27,
};

pub const Layer = enum(u8) {
    /// what the file says and nothing else can give; lw_emit writes the file from these tables alone
    stored = 0,
    /// what the stored tables mean, built by the reader when first asked for; lw_emit never reads them
    derived = 1,
    /// what the reader knows without a file: class names, attribute names, built-in functions; read with
    /// any document, null included
    catalog = 2,
    _,
};

pub const FieldType = enum(u8) {
    /// uint8_t
    u8 = 0,
    /// uint16_t
    u16 = 1,
    /// uint32_t
    u32 = 2,
    /// uint64_t
    u64 = 3,
    /// int16_t
    i16 = 4,
    /// int32_t
    i32 = 5,
    /// int64_t
    i64 = 6,
    /// float, or lw_float_bits
    f32 = 7,
    /// double
    f64 = 8,
    /// an lw_fourcc; with lw_field.refers, a key of that catalog table
    fourcc = 9,
    /// a uint16_t table number that says which table another field of the row, of type LW_FIELD_TYPE_ROW
    /// and refers LW_NO_TABLE, names a row of
    table = 10,
    /// a uint16_t table number that no other field depends on
    table_id = 11,
    /// an lw_span of bytes whose meaning the field's comment states
    span = 12,
    /// an lw_span of undecoded bytes
    undecoded = 13,
    /// an lw_span of text.
    ///
    /// With lw_field.refers (LW_T_UTF8_TEXT), the bytes the file holds, in the code page
    /// lw_summary.text_encoding names: the row lw_find gives for the span holds them in UTF-8, read as
    /// Windows-1252 where they are not valid in that code page, and a text with no row is ASCII. Without
    /// lw_field.refers, UTF-8
    text = 14,
    /// a uint32_t row of the table lw_field.refers names, or LW_NONE where the field is marked
    /// LW_FIELD_FLAG_NULLABLE
    row = 15,
    /// a run: the two members x_first and x_count, a uint32_t first row and a uint32_t count, in the table
    /// lw_field.refers names
    rows = 16,
    /// an unsigned integer of lw_field.size bytes whose values are keys of the catalog table
    /// lw_field.refers names; that table need not hold every value
    code = 17,
    /// an lw_span of classed bytes, whose kind the field's comment states
    classed = 18,
    /// an unsigned integer of lw_field.size bytes, 0 for false and 1 for true: a bool of one byte, or a
    /// uint16_t or uint32_t
    bool = 19,
    _,
};

pub const FieldFlags = packed struct(u16) {
    /// the field holds all ones (LW_NONE, LW_NO_TABLE, LW_NO_FIELD) when it has no value; a row field
    /// among them can name no row
    nullable: bool = false,
    /// the enumeration in lw_field.values names some, not all, of the values the field holds
    open: bool = false,
    /// the rows are in non-decreasing order of this field, so the rows that hold one value of it are found
    /// by bisection
    sorted: bool = false,
    /// a field of a stored table whose role is not known; lw_coverage does not count it undecoded
    role_unknown: bool = false,
    _4: u12 = 0,
};

pub const TextEncoding = enum(u32) {
    /// code page 1252
    windows_1252 = 0,
    /// code page 932
    shift_jis = 1,
    /// code page 936
    gbk = 2,
    /// code page 950
    big5 = 3,
    /// code page 949
    euc_kr = 4,
    /// UTF-8
    utf_8 = 5,
};

pub const TextEncodingBasis = enum(u32) {
    /// no text holds a byte of 0x80 or more; the code page is Windows-1252
    ascii = 0,
    /// lw_save_record.region names a locale
    region = 1,
    /// the platform of the font table is one whose texts are UTF-8
    platform = 2,
    /// a font of the font table has a name that belongs to one locale
    font = 3,
    /// a guess from the bytes of the texts
    detected = 4,
};

pub const CarriesBasis = enum(u8) {
    /// nothing says; `carries` is 0
    unknown = 0,
    /// from the object's type
    type = 1,
    /// the object has no type; from the records it holds: a format string, a path, items, a symbol
    evidence = 2,
    /// nothing in the file says; from what the reader knows of the built-in function that produces it
    catalog = 3,
};

pub const ClassRole = enum(u8) {
    /// not known
    unknown = 0,
    /// the root of a diagram or panel
    root = 1,
    /// a structure: a loop, a case structure, a sequence
    structure = 2,
    /// a frame of a structure, or the top frame of a diagram
    frame = 3,
    /// a node of a diagram
    node = 4,
    /// a terminal
    terminal = 5,
    /// a group of terminals
    terminal_cluster = 6,
    /// a wire or a part of one
    wire = 7,
    /// a decoration
    decoration = 8,
    /// a pane
    pane = 9,
    /// a container of other objects
    container = 10,
    /// a control or indicator
    control = 11,
    /// a part of another object
    part = 12,
};

pub const HeapKind = enum(u8) {
    /// the block diagram: the heap of a BDHb section, or of a BDHc section
    diagram = 0,
    /// the front panel: the heap of an FPHb section, or of an FPHc section
    panel = 1,
};

pub const ObjectFlags = packed struct(u32) {
    /// a control that shows a value and takes none.
    ///
    /// On the part that draws a terminal (lw_terminal.part_flags), it is observed set where the terminal
    /// gives its wire's value, as on terminals named "error out", and clear where the terminal takes it
    indicator: bool = false,
    _1: u2 = 0,
    /// the object's label is hidden
    label_hidden: bool = false,
    _4: u7 = 0,
    /// the object's label is drawn without its backing box
    label_no_backing: bool = false,
    _12: u2 = 0,
    /// a terminal that takes its wire's value.
    ///
    /// A terminal with this bit whose drawing part has LW_OBJECT_FLAG_INDICATOR gives its value instead,
    /// and is never wired
    input: bool = false,
    /// a terminal that takes its wire's value
    sink: bool = false,
    /// on Build Array: the inputs are joined; on a loop condition: stop if true.
    ///
    /// On a Bundle or Unbundle By Name node (class 0x63), it is observed set on Unbundle By Name and clear
    /// on Bundle By Name, with exceptions
    concatenate: bool = false,
    _17: u3 = 0,
    /// on a tunnel, together with LW_OBJECT_FLAG_BIT21: the tunnel is drawn with a center dot
    /// (LW_DRAW_FLAG_CENTER_DOT); alone, not established
    bit20: bool = false,
    /// on a tunnel, together with LW_OBJECT_FLAG_BIT20: the tunnel is drawn with a center dot; alone, not
    /// established
    bit21: bool = false,
    /// convert legacy
    convert_legacy: bool = false,
    /// a terminal drawn without its glyph
    glyph_hidden: bool = false,
    /// on a tunnel: the tunnel is drawn hollow (LW_DRAW_FLAG_HOLLOW)
    tunnel_hollow: bool = false,
    _25: u1 = 0,
    /// read lines
    read_lines: bool = false,
    _27: u5 = 0,

    /// the same bit on a case structure: Case Insensitive Match of string selector values.
    ///
    /// It is also observed set on case structures whose selector values are all numbers, and on some with
    /// none
    pub fn case_insensitive(f: ObjectFlags) bool {
        return f.tunnel_hollow;
    }
};

pub const ControlFlags = packed struct(u8) {
    /// `minimum` holds the control's minimum
    has_minimum: bool = false,
    /// `maximum` holds the control's maximum
    has_maximum: bool = false,
    _2: u6 = 0,
};

pub const NodeKind = enum(u32) {
    /// its object's class, a row of LW_T_CLASS, says what it is
    other = 0,
    /// a built-in function.
    ///
    /// what: its key of LW_T_PRIMITIVE. variant: the word that selects which of its forms is drawn, 0 when
    /// it has one form
    primitive = 1,
    /// a call of another file.
    ///
    /// what: the row of LW_T_LINK of the called file, or LW_NONE. The link is the one a LIbd section lists
    /// the call under: its offsets words (parts of slot LW_LINK_SLOT_OFFSETS, LW_LINK_SLOT_LEGACY_OFFSETS
    /// or LW_LINK_SLOT_HEAP_API_OFFSETS) list the oid of the call, or else of the call's first descendant
    /// that a link of a kind it calls lists. Of those links, it is the one of kind PUPV for a polymorphic
    /// VI call, SVVI for a strictly typed static VI reference, DyOM for a class method call, and IUVI
    /// otherwise. A strictly typed static VI reference labeled with the file's own name, bare or qualified
    /// by its libraries, names no link
    sub_vi = 2,
    /// a structure.
    ///
    /// what: its row of LW_T_STRUCTURE
    structure = 3,
    /// a constant.
    ///
    /// what: its row of LW_T_CONSTANT
    constant = 4,
    /// a call into a shared library: see `text` and `path`
    foreign_call = 5,
    /// stands for a control of the panel.
    ///
    /// what: that row of LW_T_CONTROL, or LW_NONE. Its object holds no label text: its caption is the
    /// control's label
    panel_terminal = 6,
    /// a border node of an in-place element structure, which stands for one of its terminals.
    ///
    /// what: that row of LW_T_TERMINAL; LW_NONE when it stands for none. Only an array element or cluster
    /// member border node is given one. border: which data it works on
    border = 7,
    /// an XNode, drawn as an image the file holds for it.
    ///
    /// what: the row of LW_T_IMAGE of that image, or LW_NONE
    xnode = 8,
    /// a local or global variable (class 0x32): one terminal that reads or writes the value of a control.
    ///
    /// what: the row of LW_T_LINK, of kind IUVI, of the global VI whose control it is, chosen as for
    /// LW_NODE_KIND_SUB_VI; LW_NONE when it has no link. A variable with no link is labeled with a VI's
    /// name, observed most often the file's own. Which control it names is undecoded
    variable = 9,
};

pub const BorderKind = enum(u32) {
    /// another kind of border node, or a node that is not a border node
    other = 0,
    /// an element of an array
    array_element = 1,
    /// a member of a cluster
    cluster_member = 2,
};

pub const PathBase = enum(u32) {
    /// from the root of a volume
    absolute = 0,
    /// from a folder: see lw_link_path
    relative = 1,
    /// the path type that holds no path
    not_a_path = 2,
    /// a network path
    unc = 3,
    /// a form the reader does not read: see the link part's bytes
    other = 4,
    /// no path: the row has none, or its part is a PTH0 path of no bytes
    none = 5,
};

pub const Direction = enum(u8) {
    /// not known
    unknown = 0,
    /// the terminal gives the wire's value
    source = 1,
    /// the terminal takes the wire's value
    sink = 2,
};

pub const TerminalRole = enum(u8) {
    /// a terminal of a node
    plain = 0,
    /// a tunnel through a structure's border
    tunnel = 1,
    /// the side of a shift register that gives the previous iteration's value
    shift_left = 2,
    /// the side of a shift register that takes this iteration's value
    shift_right = 3,
    /// a loop's iteration terminal
    iteration = 4,
    /// a loop's count terminal
    count = 5,
    /// stops or continues a loop
    loop_condition = 6,
    /// decides whether a conditional tunnel takes this iteration's value
    tunnel_condition = 7,
    /// a case structure's selector
    selector = 8,
    /// a tunnel on the border of a stacked sequence
    sequence_tunnel = 9,
    /// a tunnel on the border between frames of a flat sequence
    frame_tunnel = 10,
    /// an array border node of an in-place element structure
    in_place_array = 11,
    /// an index border node of an in-place element structure
    in_place_index = 12,
    /// an element border node of an in-place element structure
    in_place_element = 13,
};

pub const TerminalFlags = packed struct(u8) {
    /// a tunnel that indexes an array per iteration
    auto_index: bool = false,
    /// `attach` holds where a wire attaches
    has_attach: bool = false,
    /// `rect` holds the terminal's rectangle
    has_rect: bool = false,
    /// a condition that acts when false
    inverted: bool = false,
    _4: u4 = 0,
};

pub const NetFlags = packed struct(u32) {
    /// some end of the net is an error cluster
    @"error": bool = false,
    _1: u31 = 0,
};

pub const WireFlags = packed struct(u8) {
    /// the wire records type_code
    has_type_code: bool = false,
    /// the wire records `dimensions`
    has_dimensions: bool = false,
    /// its ends have types that name different classes or different shapes, so `type` is one reading among
    /// several
    ends_disagree: bool = false,
    _3: u5 = 0,
};

pub const RouteFidelity = enum(u8) {
    /// no segments: only the ends are known, because the file holds no route or the reader did not place
    /// it.
    ///
    /// The terminal geometry of files saved by LabVIEW 8.0 to 8.5 is undecoded
    none = 0,
    /// placed from one end; the far end was not checked
    walked = 1,
    /// placed, and it arrives at the far end
    closed = 2,
    /// the file gives no usable route; the segments are short legs drawn at the ends
    stub = 3,
};

pub const EndPlacement = enum(u32) {
    /// the wire has no segment at this end
    none = 0,
    /// where the route in the file puts it
    route = 1,
    /// on a face of `anchor`, or of a part inside it, that the wire meets; put there, not where the route
    /// in the file ends
    face = 2,
    /// at the middle of `anchor`: the head of a wire that leaves an icon
    center = 3,
    /// one step past the route's own end, in the direction that closes it onto `anchor`
    closing = 4,
    /// the end of a straight stub
    stub_straight = 5,
    /// the end of a stub with a bend
    stub_bent = 6,
};

pub const WireEndFlags = packed struct(u32) {
    /// `anchor` holds a rectangle
    has_anchor: bool = false,
    /// `meets` holds a rectangle
    has_meets: bool = false,
    /// the face of `anchor` the wire heads for lies behind its last turn: a viewer whose picture of the
    /// thing is smaller than `anchor` drops the last run if its picture's face is behind too
    behind: bool = false,
    _3: u29 = 0,
};

pub const Junction = enum(u16) {
    /// no fork: the wire only turns or ends here
    none = 0,
    /// code 0x04: branches leave up, down and right
    cross = 1,
    /// code 0x05: branches leave down and right
    down_right = 2,
    /// code 0x06: branches leave up and right
    up_right = 3,
    /// code 0x07: branches leave up and down
    up_down = 4,
    /// several runs leave the wire's first point
    origin = 5,
};

pub const ConstantKind = enum(u8) {
    /// undecoded: only `raw` holds the value, which the reader does not read by its type.
    ///
    /// `raw` is empty where the file holds the value as a number, and where the reader finds no value for
    /// the constant
    undecoded = 0,
    /// integer
    integer = 1,
    /// number
    float = 2,
    /// integer: 0 or 1
    boolean = 3,
    /// text
    text = 4,
    /// text: a path body.
    ///
    /// path_components: its components. path_base: how it is rooted
    path = 5,
    /// integer: its element count.
    ///
    /// dimensions: its dimensions. elements: one row of LW_T_CONSTANT per element. An array has no element
    /// rows when it has more than LW_CONSTANT_ELEMENT_ROWS_MAX elements of a fixed-size type (a number or
    /// a boolean), or lies within a control's default value (lw_control.default_value); `raw` then holds
    /// the elements after the dimensions, read by the element type
    array = 6,
    /// elements: one row of LW_T_CONSTANT per member, in member order
    cluster = 7,
    /// integer: the refnum the file holds
    refnum = 8,
    /// integer: whole seconds since 1904-01-01 00:00 UTC.
    ///
    /// fraction: the part of a second
    timestamp = 9,
    /// the default value of its type, and `raw` is empty: a constant of a file saved before LabVIEW 10.0
    /// with no constValue attribute (0x26c), whose type-map entry has LW_TYPE_MAP_FLAG_BIT11 and no data
    /// slot
    type_default = 10,
    /// elements: two rows of LW_T_CONSTANT of kind LW_CONSTANT_KIND_FLOAT and type LW_NONE, the real part
    /// and then the imaginary part
    complex = 11,
};

pub const TypeViewFlags = packed struct(u32) {
    /// a cluster of a boolean, a 32-bit integer and a string: an error
    error_cluster: bool = false,
    _1: u31 = 0,
};

pub const ParameterFlags = packed struct(u32) {
    _0: u8 = 0,
    /// an output: the control on its slot is an indicator
    output: bool = false,
    /// not established
    bit9: bool = false,
    /// set only on outputs.
    ///
    /// The low byte of the word is then observed to name an input slot, mostly one of the same type code;
    /// not established
    bit10: bool = false,
    /// a recommended parameter
    recommended: bool = false,
    /// a required parameter.
    ///
    /// Whether a parameter with neither this nor LW_PARAMETER_FLAG_RECOMMENDED is optional is not
    /// established
    required: bool = false,
    _13: u2 = 0,
    /// set only on parameters whose type is a refnum of kind class instance (a LabVIEW class); not
    /// established
    bit15: bool = false,
    /// not established
    bit16: bool = false,
    /// not established
    bit17: bool = false,
    _18: u14 = 0,
};

pub const DrawFlags = packed struct(u32) {
    /// inside a disabled frame
    disabled: bool = false,
    /// a case frame chosen by an error
    error_case: bool = false,
    /// a tunnel drawn hollow
    hollow: bool = false,
    /// a tunnel drawn with a center dot
    center_dot: bool = false,
    /// a border terminal drawn as the square a visible wire attaches to
    wire_terminal: bool = false,
    /// a terminal drawn as a glyph on a structure's border
    glyph: bool = false,
    /// one of the rectangles an array shell wraps its elements in; `rect` is that rectangle.
    ///
    /// The object of an array's element is drawn once, on one cell, and cell k lies k element sizes on
    /// from it inside the shell. lw_constant.first_shown gives the element the display starts at; whether
    /// the drawn cell is that element is not established
    shell_wrap: bool = false,
    /// a label of a panel, drawn by a row of LW_DRAW_PART_WHOLE; the text of a diagram label is a row of
    /// LW_DRAW_PART_TEXT
    label: bool = false,
    _8: u24 = 0,
};

pub const DrawPart = enum(u32) {
    /// everything of the object that no other row of it draws
    whole = 0,
    /// the filled box behind a label's text
    backing = 1,
    /// a label's or caption's text.
    ///
    /// A diagram label with no text of its own under a constant (an ancestor with a row of LW_T_CONSTANT)
    /// shows the nearest such constant's value
    text = 2,
    /// the arrow from a label to what it is attached to; the only row that draws the attachment arrow
    /// object (class 0x177)
    arrow = 3,
    /// the strip of a case selector, without its text
    strip = 4,
};

pub const LabelFlags = packed struct(u32) {
    /// the label is hidden
    hidden: bool = false,
    /// the text is centered
    centered: bool = false,
    /// the text is inset
    inset: bool = false,
    /// the label has no backing box
    no_backing: bool = false,
    /// the text is bold
    bold: bool = false,
    _5: u27 = 0,
};

pub const ObjectTextKind = enum(u32) {
    /// its description: the first 0x19 slot, empty slots counted, of the tip strip object (class 0xc1)
    /// under it.
    ///
    /// The file does not name the slot; this reading rests on the texts it holds
    help = 0,
    /// its tip strip: the second 0x19 slot of that tip strip object.
    ///
    /// The file does not name the slot; this reading rests on the texts it holds
    tip = 1,
    /// a format string for its value
    format = 2,
    /// the name of a plot
    plot_name = 3,
    /// the function a foreign call names
    symbol = 4,
    /// the name of a method
    method = 5,
    /// the label of an item
    item_label = 6,
    /// one item of an enum or ring, in order; one row per item
    item = 7,
    /// a 0x19 text inside a list of an object other than a tip strip.
    ///
    /// Such texts are observed as the names of the frames of some structures, the rows of a listbox and
    /// the entries of a graph legend; which of these a text is, is not established
    listed = 8,
    /// the name of a property item (class 0x110) of a diagram: its propItemName attribute (0x231), such as
    /// App.UserName
    property_item = 9,
};

pub const StructureKind = enum(u32) {
    /// another kind; not observed
    other = 0,
    /// a For Loop
    @"for" = 1,
    /// a While Loop
    @"while" = 2,
    /// a case structure
    case = 3,
    /// a stacked sequence
    stacked_sequence = 4,
    /// a flat sequence
    flat_sequence = 5,
    /// a diagram disable structure
    disable = 6,
    /// an event structure
    event = 7,
    /// a timed loop
    timed_loop = 8,
    /// an in-place element structure
    in_place = 9,
    /// a MathScript node
    math_script = 10,
};

pub const FrameFlags = packed struct(u32) {
    /// the frame of a disable structure whose code does not run
    disabled: bool = false,
    _1: u31 = 0,
};

pub const CaseTextForm = enum(u16) {
    /// the selector is a number: `low` and `high`
    number = 0,
    /// the selector is a string: `text`
    text = 1,
    /// the selector is a string of up to four characters packed in `low`; `text` holds them, as
    /// lw_object.label holds a packed label
    packed_text = 2,
};

pub const Bound = enum(u8) {
    /// a single value, not a range
    single = 0,
    /// the range includes this end
    inclusive = 1,
    /// the range is unbounded at this end
    open = 2,
};

pub const FaultReason = enum(u32) {
    /// the heap is too short to hold its length word
    heap_too_short = 0,
    /// framing of the heap stopped at lw_fault.at
    heap_truncated = 1,
    /// framing of the heap stopped at lw_fault.at
    heap_unknown_lead = 2,
    /// framing of the heap stopped at lw_fault.at
    heap_marker = 3,
    /// framing of the heap stopped at lw_fault.at
    heap_list_lead = 4,
    /// framing of the heap stopped at lw_fault.at
    heap_item_tag = 5,
    /// framing of the heap stopped at lw_fault.at
    heap_wide_escape = 6,
    /// framing of the heap stopped at lw_fault.at
    heap_reference_form = 7,
    /// framing of the heap stopped at lw_fault.at
    heap_close_list = 8,
    /// framing of the heap stopped at lw_fault.at
    heap_close_unopened = 9,
    /// framing of the heap stopped at lw_fault.at
    heap_close_mismatch = 10,
    /// the body begins with the RSRC magic but does not parse as a file, or is nested too deep
    nested_file_refused = 11,
    /// the body does not read as a type pool
    types_undecoded = 12,
    /// the rows read from the body do not encode back to it; lw_fault.at is the first byte where they
    /// differ
    reencode_differs = 13,
    /// the body does not read as a type map
    type_map_undecoded = 14,
    /// the body does not read as a heap type list
    heap_type_list_undecoded = 15,
    /// the body does not read as a link list
    link_undecoded = 16,
    /// the walk of the links stopped at lw_fault.at
    link_stopped = 17,
    /// no saving version, type map or type pool to read the data space by
    data_space_no_context = 18,
    /// the body does not read as a data space
    data_space_undecoded = 19,
    /// the walk of the default values stopped at lw_fault.at
    data_space_stopped = 20,
    /// the body does not read in the form its section tag declares
    declared_undecoded = 21,
    /// framing of the heap stopped at lw_fault.at
    heap_length_width = 22,
    /// a heap in the BDHc/FPHc or BDHP/FPHP form: no object is derived from it
    older_form_not_derived = 23,
};

pub const Wrapper = enum(u16) {
    /// nothing: the bytes are the RSRC image
    none = 0,
    /// a PNG image, in its niVI chunk
    png = 1,
};

pub const RecordShape = enum(u8) {
    /// opens an object.
    ///
    /// value: its oid. extent: its class code
    object = 0,
    /// opens a list scope.
    ///
    /// value: its first row of LW_T_ITEM. extent: its item count
    list = 1,
    /// an attribute that holds a number.
    ///
    /// value: the number. extent: the bytes it took, 0 to 4
    number = 2,
    /// an attribute that holds bytes.
    ///
    /// value: their offset in the pool. extent: their length
    bytes = 3,
    /// names another object.
    ///
    /// value: its oid. extent: 0
    reference = 4,
    /// two bytes that open nothing.
    ///
    /// value: the first of them; not observed
    token = 5,
};

pub const RecordFlags = packed struct(u8) {
    /// a length is written in the next wider of its three forms than it needs; not observed
    long_length: bool = false,
    /// the oid of an object or reference fits two bytes and is written in six
    wide_oid: bool = false,
    /// the scope this record opens is never closed; not observed
    unclosed: bool = false,
    /// an LW_RECORD_SHAPE_BYTES record whose id is an opcode, not an attribute id
    opcode: bool = false,
    /// an LW_RECORD_SHAPE_NUMBER record of no bytes that stands for 1, not 0
    one: bool = false,
    /// an LW_RECORD_SHAPE_LIST record whose items share one tag byte
    short_list: bool = false,
    /// an object or reference of lw_c_heap whose tag 0xfd has no oid after it; value: 0
    bare_oid: bool = false,
    /// an object or reference of lw_c_heap with the tag 0xf8 in place of 0xfd and no oid after it; value:
    /// 0
    void_oid: bool = false,
};

pub const ItemKind = enum(u32) {
    /// a number
    number = 0,
    /// an oid written in two bytes; not observed
    oid = 1,
    /// an oid written in six bytes; not observed
    wide_oid = 2,
    /// a number under the item tag 0xfa; how it differs from LW_ITEM_KIND_NUMBER is not established
    number_fa = 3,
};

pub const TypeGrammar = enum(u32) {
    /// LabVIEW 8.6 and later: one pool per file, in the VCTP section
    pool = 0,
    /// before 8.6: each section that needs types carries its own
    @"inline" = 1,
    /// a flattened variant's own: a numeric type carries its property byte and an enumeration none; the
    /// top-level list's count and indices are packed words
    variant = 2,
};

pub const TypeShape = enum(u8) {
    /// nothing more
    empty = 0,
    /// a: the property byte (pool grammar only)
    numeric = 1,
    /// a: the property byte.
    ///
    /// texts: the items
    @"enum" = 2,
    /// a: the maximum length, LW_NONE when unbounded
    string = 3,
    /// a: the type index of the element.
    ///
    /// words: one size per dimension
    array = 4,
    /// words: the type index of each member
    cluster = 5,
    /// a connector pane.
    ///
    /// words: the type index of each parameter. a: the trailer's flag half-word. b: the connector pattern
    /// word: the pattern is 4800 + (b >> 3), from 4800 to 4835, and b & 7 turns it, 1 a quarter turn
    /// clockwise and 2 a half turn, as the terminals of call sites lie. A turn of 3 or 6 is observed only
    /// on function types that no connector pane names, and its meaning is not established. c: the bytes of
    /// each parameter's flag word, 4 or 2; 0 when the trailer is not read, and rest then holds it. extra:
    /// each parameter's flag word (lw_parameter_flags), then one word per byte of the counted list that
    /// ends the trailer; role not known
    function = 6,
    /// a: the flavor, a key of LW_T_MEASURE_FLAVOR
    measure = 7,
    /// a: the kind, a key of LW_T_REFNUM_KIND.
    ///
    /// b: 1 when a client list is present. words: the type index of each client. texts, by kind: - a class
    /// instance: the qualified name of the LabVIEW class; - a control: the parts of the item's name; - a
    /// dot_net refnum: the type name; - a tag refnum of kind visa, ivi, user_defined, user_defined_tag or
    /// user_defined_tag_flattened: the name, then, except for visa, a second name whose role is not
    /// established. extra, by kind, when what follows is read: - a control: a flag half-word and an item
    /// half-word, then, when the item half-word is not 0, the four characters that name the item; - a
    /// class instance, or a data value reference: the byte after its name or client list; - an event
    /// registration: the half-word before its count, then per event a half-word, a word and a half-word; -
    /// a dot_net refnum: the word before its counted type name; - an auto_ref refnum: its lead byte, then
    /// the words after its count byte, five per entry and two more; - a tag refnum: its counted
    /// half-words, then the version word of the LabVIEW version that saved the document, as
    /// lw_save_record.version. rest: what follows when it is not read, and what follows a tag refnum's
    /// version
    refnum = 8,
    /// a: the type index of the target
    pointer = 9,
    /// a: the flag word.
    ///
    /// b: the row of LW_T_TYPE that holds the base. texts: the parts of its name. A typedef row carries no
    /// label: the label shown is its base's. A pool may hold a second typedef of the same name whose base
    /// is the plain integer of an enum's width, with no labels; it is read as stored
    typedef = 10,
    /// a: the id
    poly = 11,
    /// a: the kind.
    ///
    /// b: the four bytes before it; role not known. extra: the word after the kind, when the body holds
    /// one: the version word of the LabVIEW version that saved the document, as lw_save_record.version.
    /// rest: what follows it
    tag = 12,
    /// rest: the whole body, undecoded.
    ///
    /// File layout of a fixed-point type (code 0x5f), 56 bytes: a flag byte, whose bit 0x08 is not
    /// established; a byte whose bit 0x40 is set for a signed type; a u16 word length; an i32 integer word
    /// length; then its minimum, its maximum and its delta. Each of those is a u16 lead, a u16 word
    /// length, an i32 integer word length and an i64 mantissa, and its value is the mantissa times 2 to
    /// the power of the integer word length less the word length. Each value has a word length of its own.
    /// The lead is 0 or 1, and 1 for a negative value; role not known. The minimum and maximum are the
    /// range of the type's word length, integer word length and sign, and the delta is its step
    other = 13,
    /// a: the size of its value in bytes, as the walk of the data space reads it
    block = 14,
    /// a: the type index of the type it holds.
    ///
    /// b: the word before that index, which the walk of the data space reads as the size in bytes of an
    /// aligned block's value and as the number of elements of a repeated block
    block_of = 15,
    /// a: the type index of the type it holds
    holder = 16,
    /// words: the type index of each type it holds
    map = 17,
    /// a: the property byte (not in the inline grammar).
    ///
    /// words: two half-words per unit, as stored, whose roles are not established
    unit = 18,
};

pub const TypeMapForm = enum(u32) {
    /// by top-level position in the file's pool
    indexed = 0,
    /// by type index in the section's own pool
    @"inline" = 1,
};

pub const TypeMapFlags = packed struct(u32) {
    /// the entry's whole value is stored
    whole_value: bool = false,
    _1: u1 = 0,
    /// a cluster entry of which one member is stored: member 2, counted from 0, before LabVIEW 10.0, and
    /// member 1 from 10.0
    panel_operation: bool = false,
    /// no value is stored
    bit3: bool = false,
    /// a cluster entry of which members 1 to 3, counted from 0, are stored
    chart_history: bool = false,
    /// read as a cluster entry of which member 3, counted from 0, is stored; not observed
    member3_stored: bool = false,
    /// read as a cluster entry of which member 2, counted from 0, is stored; not observed
    member2_stored: bool = false,
    _7: u2 = 0,
    /// read as leaving out the first of the members a cluster entry stores; not observed
    first_member_skipped: bool = false,
    /// no value is stored; not observed
    bit10: bool = false,
    /// no value is stored.
    ///
    /// Before LabVIEW 10.0, the value of a constant that names the entry is the default value of its type
    bit11: bool = false,
    _12: u1 = 0,
    /// the entry's whole value is stored, unless the entry has LW_TYPE_MAP_FLAG_BIT3,
    /// LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11
    has_save_data: bool = false,
    _14: u18 = 0,
};

pub const HeapTypeListForm = enum(u32) {
    /// a: how many types the heaps use.
    ///
    /// b: the top-level position of the first, counted from 1
    compact = 0,
    /// a: one word; role not known
    word = 1,
    /// pool: the section's own pool.
    ///
    /// words: one type index per heap type; an object's typeDescIndex attribute (0x13a) is a position in
    /// words, counted from 1
    @"inline" = 2,
    /// rest: the whole body
    other = 3,
};

pub const LinkPartKind = enum(u16) {
    /// a qualified name.
    ///
    /// value: its first row of LW_T_TEXT. extent: its count
    name = 0,
    /// a path.
    ///
    /// value: the path's four-character form. bytes: its body
    path = 1,
    /// bytes: a text
    text = 2,
    /// value: a number.
    ///
    /// extent: the bytes it took
    number = 3,
    /// value: its first row of LW_T_WORD.
    ///
    /// extent: its count
    words = 4,
    /// undecoded: bytes the grammar steps over; for slot LW_LINK_SLOT_API_CACHE_DATA, the bytes after a
    /// big-endian u32 that counts them
    skip = 5,
};

pub const LinkSlot = enum(u16) {
    /// the target's qualified name: the LabVIEW libraries that own it, outermost first, then its name
    basic_name = 0,
    /// the path of the target file: a link's first path
    basic_path = 1,
    /// the four bytes after a path of no bytes; role not known
    path_empty_tail = 2,
    /// the bytes after the basic path, in files of LabVIEW 8.5 and later; role not known
    basic_tail = 3,
    /// a number of two bytes, or of four when its top bit is set; role not known
    two_word = 4,
    /// from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows
    vi_reference_flag = 5,
    /// twelve bytes of a typed link; role not known
    vi_reference = 6,
    /// four bytes that end a typed link, from LabVIEW 12; role not known
    typed_tail = 7,
    /// words: oids of objects of the linking file that use the target
    offsets = 8,
    /// words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS
    legacy_offsets = 9,
    /// the path of the file of the LabVIEW library that owns the target; empty when none is recorded
    heap_path = 10,
    /// a name an IUVI link holds after its paths; role not known
    sub_vi_name = 11,
    /// a byte; of a VIVI link, not 0 when a GUID follows
    flag = 12,
    /// bytes of a fixed length; role not known
    fixed_skip = 13,
    /// a qualified name of a list of names and paths
    name = 14,
    /// the path that follows an LW_LINK_SLOT_NAME
    path = 15,
    /// a boolean of one or two bytes; role not known
    boolean = 16,
    /// a text with a four-byte length, whose role depends on the link's kind
    string = 17,
    /// the number of entries of the list that follows
    count = 18,
    /// the head of an API cache; role not known
    api_cache_head = 19,
    /// numbers of an API cache; role not known
    api_cache = 20,
    /// LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI
    heap_api_offsets = 21,
    /// four bytes before the offsets of a link to a file; role not known
    file_tail = 22,
    /// the path of a .NET assembly, from LabVIEW 10
    assembly_path = 23,
    /// one of the four names of a .NET assembly, before LabVIEW 8.5; not observed
    assembly_name = 24,
    /// the name of the function a shared-library link calls
    function_name = 25,
    /// a type descriptor, stepped over undecoded
    type_descriptor = 26,
    /// a top-level type index after the type descriptors; role not known
    top_index = 27,
    /// the owners of a member, outermost first
    member_owners = 28,
    /// the length byte of a member's name record
    member_length = 29,
    /// the tag byte of a member's name record; role not known
    member_tag = 30,
    /// the member's name
    member_name = 31,
    /// the GUID of a VIVI link, as 36 characters
    guid = 32,
    /// the counted bytes of an API cache, held as LW_LINK_PART_KIND_SKIP; role not known
    api_cache_data = 33,
};

pub const TextForm = enum(u32) {
    /// text: one Pascal string, a length byte and the text
    pascal = 0,
    /// text: a u32 length and the text.
    ///
    /// slack: the zero bytes after it
    counted = 1,
    /// a PTH0 path.
    ///
    /// value: its path type. texts: its components
    path = 2,
    /// texts: a u32 count and one Pascal string per text
    list = 3,
    /// a u32 count, then that many names and that many values, each a u32 length and text.
    ///
    /// texts: the names, then the values
    symbols = 4,
    /// two counted tables of entries, each a u32 length and text; the first table's entries are each led
    /// by two words, the second's by one.
    ///
    /// value: the first table's entry count. words: the leading words in file order. texts: the entries'
    /// texts in file order
    bookmarks = 5,
    /// texts: a u32 count and one 256-byte field per text, a Pascal string and zero fill
    slots = 6,
    /// a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows it, a u16 path
    /// type and a u16-counted list of Pascal strings.
    ///
    /// words: per path, its type and its component count. texts: the components in file order
    paths = 7,
    /// texts: each a u32 length and the text, to the end of the section
    counted_list = 8,
    /// texts: a u16 count and one Pascal string per text
    short_list = 9,
};

pub const NumberForm = enum(u32) {
    /// words: big-endian u32 words from the start of the body; rest follows them
    words = 0,
    /// a big-endian u32 count, then words: that many big-endian u32 words
    counted = 1,
    /// words: big-endian u16 numbers that fill the body
    halves = 2,
    /// a little-endian u16 count, then words: that many little-endian u16 numbers
    little_counted = 3,
    /// a big-endian u32 count, then records: that many lw_number_record of two big-endian u32 words and a
    /// byte
    records = 4,
    /// a big-endian u32 count, then records: that many lw_number_record of a lead byte (lw_number_scope)
    /// and, unless the lead closes a scope, a big-endian u32 word
    scopes = 5,
    /// value: how many zero bytes lead the body; rest follows them
    zeros = 6,
    /// words: the bytes that fill the body
    bytes = 7,
    /// words: little-endian u32 words from the start of the body; rest follows them
    little_words = 8,
};

pub const NumberScope = enum(u8) {
    /// no lead: a record of form LW_NUMBER_FORM_RECORDS
    none = 0,
    /// a word follows
    item = 1,
    /// a word follows; opens a scope
    open = 2,
    /// no word follows; closes the scope opened last
    close = 3,
};

pub const DigestForm = enum(u32) {
    /// the digests alone
    plain = 0,
    /// a little-endian u32 version, then the digests
    versioned = 1,
};

pub const ViStatusFlags = packed struct(u32) {
    /// a bad signal
    bad_signal: bool = false,
    /// a bad node
    bad_node: bool = false,
    /// a bad link to a sub-VI
    bad_sub_vi_link: bool = false,
    /// a bad sub-VI
    bad_sub_vi: bool = false,
    /// not reservable; not observed
    not_reservable: bool = false,
    /// several instances of the VI may run in parallel
    reentrant: bool = false,
    /// close the front panel after the VI runs, if it was closed before the call
    close_after_call: bool = false,
    /// reentrant instances are pooled
    pooled_reentrancy: bool = false,
    /// load the front panel
    load_panel: bool = false,
    /// the block diagram is not available; not observed
    no_diagram: bool = false,
    /// show the front panel when the VI is loaded
    show_panel_on_load: bool = false,
    /// a dynamic-dispatch VI; not observed
    dynamic_dispatch: bool = false,
    /// suspend when called; not observed
    breakpoint_set: bool = false,
    /// observed set in every file whose BDPW section's first digest is not the MD5 digest of no bytes, and
    /// in others; not every file it is set in has an owning library, and its meaning is not established
    library_protected: bool = false,
    /// run the VI when it opens
    run_on_open: bool = false,
    /// show the front panel when the VI is called
    show_panel_on_call: bool = false,
    /// the compile failed; not observed
    bad_compile: bool = false,
    /// a subroutine-priority VI; priority is then LW_VI_PRIORITY_SUBROUTINE
    subroutine: bool = false,
    /// record the data space
    record_data_space: bool = false,
    /// a compiler bug; not observed
    compiler_bug: bool = false,
    /// a typedef control
    typedef: bool = false,
    /// a strict-typedef control
    strict_typedef: bool = false,
    /// a bad data display object
    bad_data_display_object: bool = false,
    /// the control was changed in the control editor; not observed
    control_edit_changed: bool = false,
    /// save parallel
    save_parallel: bool = false,
    /// the owning library has a problem that stops the VI running
    library_issues_no_run: bool = false,
    /// automatic preallocation is allowed
    allow_auto_preallocation: bool = false,
    /// saved by an evaluation copy: its pictures carry a watermark
    evaluation: bool = false,
    /// saved by a student copy: its pictures carry a watermark
    student: bool = false,
    /// has insane items
    has_insane_items: bool = false,
    /// has property type issues
    property_type_issues: bool = false,
    /// a broken polymorphic VI; not observed
    broken_polymorphic_vi: bool = false,
};

pub const ViOptionFlags = packed struct(u32) {
    /// tagged and not edited; not observed
    tagged_and_not_edited: bool = false,
    /// hide the caption of an instance VI
    hide_instance_vi_caption: bool = false,
    /// hidden from the hierarchy window and the lists of unopened sub-VIs
    system_vi: bool = false,
    /// a visible VI
    visible_vi: bool = false,
    /// a debug window VI; not observed
    debug_window_vi: bool = false,
    /// template mask
    template_mask: bool = false,
    /// transactions are disabled: the VI is a template
    suppress_transaction: bool = false,
    /// a dynamic-dispatch VI that always calls its parent
    always_calls_parent: bool = false,
    /// an undo or redo changed no types; not observed
    undo_redo_changed_no_types: bool = false,
    /// the diagram is safe to inline
    inlinable_diagram: bool = false,
    /// the compiled code is saved in a separate file
    source_only: bool = false,
    /// inline into static callers when the diagram allows; not observed
    inline_if_possible: bool = false,
    /// a transaction is failing; not observed
    transaction_failing: bool = false,
    /// SSE optimization is disabled; not observed
    sse_optimization_off: bool = false,
    /// student only; not observed
    student_only: bool = false,
    /// evaluation only; not observed
    evaluation_only: bool = false,
    /// a polymorphic VI that adapts to the wired type
    allow_polymorphic_type_adapt: bool = false,
    /// inlined into static callers
    should_inline: bool = false,
    /// recalculate the front panel's data space; not observed
    recalculate_panel_data_space: bool = false,
    /// a polymorphic VI; not observed, while polymorphic VIs are observed of kind LW_VI_KIND_POLYMORPHIC
    polymorphic_vi: bool = false,
    /// a LabVIEW class may be passed to a shared library; not observed
    can_pass_class_to_dll: bool = false,
    /// an undo or redo is in progress; not observed
    undo_redo_in_progress: bool = false,
    /// draw the instance icon rather than the polymorphic VI's
    draw_instance_icon: bool = false,
    /// show the polymorphic selector when the VI is placed on a diagram
    show_polymorphic_selector: bool = false,
    /// clear charts and other indicators when called
    clear_indicators_on_call: bool = false,
    /// show a grown view by default
    default_grown_view: bool = false,
    /// do not clone; not observed
    do_not_clone: bool = false,
    /// the private data of a LabVIEW class; not observed
    private_data_for_class: bool = false,
    /// an instance VI of an Express VI
    instance_vi: bool = false,
    /// automatic error handling
    default_error_handling: bool = false,
    /// a remote front panel
    remote_panel: bool = false,
    /// do not draw the halo of an instance
    suppress_instance_halo: bool = false,
};

pub const ViWindowFlags = packed struct(u16) {
    _0: u1 = 0,
    /// floating, or hidden when the LabVIEW software is not the active application; LW_VI_WINDOW_FLAG_BIT9
    /// repeats it
    floating: bool = false,
    _2: u1 = 0,
    /// the user may close the window
    can_close: bool = false,
    /// the user may resize the window
    can_resize: bool = false,
    /// the user may minimize the window
    can_minimize: bool = false,
    /// the window runs transparently
    transparent: bool = false,
    _7: u2 = 0,
    /// observed set exactly when LW_VI_WINDOW_FLAG_FLOATING is
    bit9: bool = false,
    _10: u6 = 0,
};

pub const ViHiddenButtonFlags = packed struct(u16) {
    /// the Run button
    run: bool = false,
    _1: u4 = 0,
    /// the Run Continuously button
    run_continuously: bool = false,
    _6: u1 = 0,
    /// the Abort button
    abort: bool = false,
    _8: u8 = 0,
};

pub const ViPanelFlags = packed struct(u16) {
    /// show the vertical scroll bar
    vertical_scroll_bar: bool = false,
    /// show the horizontal scroll bar
    horizontal_scroll_bar: bool = false,
    /// show the title bar
    title_bar: bool = false,
    /// show the toolbar while the VI runs
    toolbar: bool = false,
    /// show the menu bar while the VI runs
    menu_bar: bool = false,
    /// center the window when the VI runs
    auto_center: bool = false,
    /// maximize the window when the VI runs
    size_to_screen: bool = false,
    /// no default run-time shortcut menus on front-panel objects
    no_runtime_popup: bool = false,
    /// highlight the Boolean control whose shortcut key is Enter
    mark_return_button: bool = false,
    _9: u1 = 0,
    /// keep the window's proportions across monitor resolutions
    scale_proportionally: bool = false,
    _11: u5 = 0,
};

pub const ViStateFlags = packed struct(u32) {
    _0: u9 = 0,
    /// breakpoints, probes, highlighting and single-stepping are allowed
    debug_capable: bool = false,
    _10: u5 = 0,
    /// print the front panel every time the VI completes; not observed
    print_after_execution: bool = false,
    _16: u16 = 0,
};

pub const ViPriority = enum(u16) {
    /// background priority; not observed
    background = 0,
    /// normal priority
    normal = 1,
    /// above normal priority
    above_normal = 2,
    /// high priority; not observed
    high = 3,
    /// time-critical priority
    time_critical = 4,
    /// subroutine priority, set together with LW_VI_STATUS_FLAG_SUBROUTINE
    subroutine = 5,
    _,
};

pub const ViKind = enum(u16) {
    /// a dialog-box VI; not observed
    dialog = 0,
    /// a custom-probe VI; not observed
    probe = 1,
    /// a VI with a front panel and a block diagram
    standard = 2,
    /// a clipboard VI; not observed
    clipboard = 3,
    /// the VI behind a global variable
    global = 4,
    /// a hierarchy VI; not observed
    hierarchy = 5,
    /// a custom control or indicator
    control = 6,
    /// a configuration VI; not observed
    config = 7,
    /// a proxy-caller VI; not observed
    proxy_caller = 8,
    /// a proxy-callee VI; not observed
    proxy_callee = 9,
    /// a simulation subsystem; not observed
    subsystem = 10,
    /// a polymorphic VI.
    ///
    /// Its instances are the files of its VIVI links; its CPST section holds one menu text per instance,
    /// not the instances' names
    polymorphic = 11,
    /// an XControl facade
    facade = 12,
    /// an XControl method
    method = 13,
    _,
};

pub const ViExecutionSystem = enum(i32) {
    /// the caller's execution system
    same_as_caller = -1,
    /// the user interface
    user_interface = 0,
    /// standard
    standard = 1,
    /// instrument I/O
    instrument_io = 2,
    /// data acquisition; not observed
    data_acquisition = 3,
    /// other 1; not observed
    other1 = 4,
    /// other 2
    other2 = 5,
    _,
};

pub const ViControlStyle = enum(u16) {
    /// modern
    modern = 0,
    /// classic
    classic = 1,
    /// system
    system = 2,
    /// silver
    silver = 3,
    /// NXG
    nxg = 4,
    _,
};

pub const SaveTailForm = enum(u32) {
    /// nothing follows digest_96
    none = 0,
    /// unknown_112 and unknown_116
    words = 1,
    /// those words, then unknown_120
    guid = 2,
    /// those, then unknown_136 as one byte
    guid_byte = 3,
    /// those words and unknown_120, then unknown_136 and unknown_140
    guid_words = 4,
    /// those, then digest_144
    digest = 5,
    /// rest: what follows digest_96 takes none of these forms; not observed
    other = 6,
};

pub const TypeRefForm = enum(u32) {
    /// index: a big-endian u16 top-level position, counted from 1, in the document's one VCTP pool
    index = 0,
    /// pool: the section's own type pool, whose one top-level type is the type
    pool = 1,
    /// a big-endian u16 equal to the body's length, then rest
    prefixed = 2,
};

pub const ImageForm = enum(u32) {
    /// the geometry alone; not observed
    header = 0,
    /// the head and six more bytes, then a PNG image
    png = 1,
    /// the head and eight more bytes, then a PNG image
    padded_png = 2,
    /// the head and six more bytes, then pixels
    raster = 3,
};

pub const PictureForm = enum(u32) {
    /// a PNG image
    png = 0,
    /// an MNG animation
    mng = 1,
};

pub const CodeForm = enum(u32) {
    /// only the header is read: rest holds what follows it
    image = 0,
    /// regions, a fixup table and a trailer, laid out as lw_code says
    regions = 1,
    /// one region, a list of entries, a list of pages and a trailer, laid out as lw_code says
    lists = 2,
};

pub const TagStoreForm = enum(u32) {
    /// entries: the VI's tags
    vi = 0,
    /// the BDTS and FPTS sections.
    ///
    /// objects: an oid and a tag count per object. entries: their tags in turn
    diagram = 1,
};

pub const TagValueFraming = enum(u32) {
    /// the flattened variant alone
    bare = 0,
    /// a big-endian u32 length, then the flattened variant
    length = 1,
    /// a big-endian u32 length that counts its own four bytes, then the value
    self_length = 2,
};

pub const IconPictureForm = enum(u32) {
    /// picture: the whole picture, not read
    other = 0,
    /// one drawing instruction of opcode 0x1d: the pixel head and the pixels
    pixmap = 1,
    /// one drawing instruction of opcode 0x28: the pixel head, the pixels and a mask
    masked = 2,
};

pub const Standing = enum(u16) {
    /// the reader gives no name
    unnamed = 0,
    /// the name says only what part the thing plays, with its code: "Node (0x0189)"
    shape_only = 1,
    /// the name is a reading that is not established
    inferred = 2,
    /// the name is established
    confirmed = 3,
};

pub const IdSpace = enum(u16) {
    /// LW_RECORD_SHAPE_NUMBER, and LW_RECORD_SHAPE_BYTES without LW_RECORD_FLAG_OPCODE
    attribute = 0,
    /// LW_RECORD_SHAPE_BYTES with LW_RECORD_FLAG_OPCODE
    opcode = 1,
    /// LW_RECORD_SHAPE_REFERENCE
    reference = 2,
    /// LW_RECORD_SHAPE_LIST
    list = 3,
    /// LW_RECORD_SHAPE_TOKEN
    token = 4,
};

pub const ValueKind = enum(u16) {
    /// not known
    unknown = 0,
    /// a number
    number = 1,
    /// a set of flags
    flag = 2,
    /// a color
    color = 3,
    /// one of a set of named values
    @"enum" = 4,
    /// an index or count
    ordinal = 5,
    /// a coordinate
    coordinate = 6,
    /// a size
    size = 7,
    /// a point
    point = 8,
    /// up to four characters packed in a number, the first in the highest byte
    packed_text = 9,
    /// a rectangle
    rect = 10,
    /// a double
    f64 = 11,
    /// an oid
    oid = 12,
    /// a text
    text = 13,
    /// a table of texts
    string_table = 14,
    /// a path
    path = 15,
    /// a flattened value
    flattened = 16,
    /// a number, or bytes: the compressed table of a wire's segments, which the wire derivation reads
    wire_table = 17,
};

pub const TypeFamily = enum(u8) {
    /// another kind
    other = 0,
    /// no data
    void = 1,
    /// signed and unsigned integers of every width
    integer = 2,
    /// real floating-point numbers of every width
    float = 3,
    /// complex numbers
    complex = 4,
    /// fixed-point numbers
    fixed_point = 5,
    /// an integer with named values
    @"enum" = 6,
    /// booleans
    boolean = 7,
    /// strings
    string = 8,
    /// paths
    path = 9,
    /// pictures
    picture = 10,
    /// timestamps
    timestamp = 11,
    /// arrays
    array = 12,
    /// clusters
    cluster = 13,
    /// variants
    variant = 14,
    /// waveforms and digital data
    waveform = 15,
    /// refnums
    refnum = 16,
    /// an object of a LabVIEW class
    class = 17,
    /// a connector pane
    function = 18,
    /// a typedef
    typedef = 19,
    /// names of channels, tasks, resources and the like
    tag = 20,
};

pub const NumericKind = enum(u8) {
    /// not a number: a boolean, or a code whose values have no fixed width
    none = 0,
    /// a two's-complement integer
    signed = 1,
    /// an unsigned integer, the value of an enum among them
    unsigned = 2,
    /// a binary floating-point number; of 16 bytes, extended precision
    float = 3,
    /// two floating-point numbers of half the width each, the real part and then the imaginary part
    complex = 4,
};

pub const NameBasis = enum(u32) {
    /// the id has no name
    none = 0,
    /// a label that files give nodes with the id
    corpus_label = 1,
    /// the position of the id among neighboring ids whose names are known
    adjacency = 2,
    /// the icon drawn for the id, matched by eye to a documented function
    review = 3,
    /// the names that files give the id's terminals, matched to the terminal list of one documented
    /// function
    terminal_names = 4,
};

pub const File = extern struct {
    /// what the file is: LVIN a VI, LVCC a control, LVAR a library, LMNU a menu
    kind: u32,
    /// the program that wrote the file, as the header names it
    creator: u32,
    /// the format version word of the header
    format: u16,
    /// what the RSRC image was found inside; lw_emit writes the image alone
    wrapper: Wrapper,
    /// where the RSRC image starts in the bytes lw_parse was given: 0 when unwrapped; in a PNG, the start
    /// of the niVI chunk's data, whose type is the four bytes at image_at - 4 and whose length is the
    /// big-endian u32 at image_at - 8; 0 for a document from lw_open
    image_at: u32,

    pub const header_name = "lw_file";
    pub const sorted = [_][]const u8{};
};

pub const Section = extern struct {
    /// the section tag, which its block shares
    tag: u32,
    /// the section's id within its block
    id: i32,
    /// its name; empty when the section has none.
    ///
    /// A section of a VI that holds a file is observed to have none
    name: refs.TextSpan,
    /// its place among the sections in the data area, counted from 0
    data_order: u32,
    /// its place among the named sections in the name table, counted from 0; LW_NONE when it has no name
    name_order: u32,
    /// 1 when its stored bytes are compressed (see lw_file)
    compressed: refs.Flag(u16),
    /// the table that holds its head row; LW_T_FILE for a section that holds a file
    body_table: Table,
    /// its head row in that table.
    ///
    /// For LW_T_FILE, the section's place among the sections of this document that hold a file, in section
    /// order; lw_open gives that file
    body: u32,

    pub const header_name = "lw_section";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        id: i32,
        tag: u32,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u32, @bitCast(k.id))) << 0;
            v |= @as(u64, @as(u32, @bitCast(k.tag))) << 32;
            return v;
        }
    };
};

pub const Opaque = extern struct {
    /// the section's body
    bytes: refs.BytesSpan,

    pub const header_name = "lw_opaque";
    pub const sorted = [_][]const u8{};
};

pub const Deviation = extern struct {
    /// the rule the file breaks
    rule: Rule,
    /// the table of the row the rule applies to
    table: Table,
    /// that row
    row: u32,
    /// what the file holds in place of what the rule implies
    bytes: refs.BytesSpan,

    pub const header_name = "lw_deviation";
    pub const sorted = [_][]const u8{};
};

pub const Word = extern struct {
    /// one number of a list that a row owns
    value: u32,

    pub const header_name = "lw_word";
    pub const sorted = [_][]const u8{};
};

pub const Text = extern struct {
    /// one text of a list that a row owns
    text: refs.TextSpan,

    pub const header_name = "lw_text";
    pub const sorted = [_][]const u8{};
};

pub const Heap = extern struct {
    /// the section
    section: SectionRow,
    /// its records, in file order
    records: refs.Run(Table.record, Record),
    /// what follows the last record the reader could frame
    rest: refs.BytesSpan,

    pub const header_name = "lw_heap";
    pub const sorted = [_][]const u8{};
};

pub const Record = extern struct {
    /// one past the last row inside its scope; its own row + 1 when it opens none
    end: u32,
    /// its id: 10 bits, the page in bits 8 and 9.
    ///
    /// The row of LW_T_ATTRIBUTE that documents it has the key (space << 16) | id, where space is the
    /// lw_id_space of the record's shape and flags; an LW_RECORD_SHAPE_OBJECT record's id is documented in
    /// none
    id: u16,
    /// what the record is
    shape: RecordShape,
    /// how it departs from the usual encoding
    flags: RecordFlags,
    /// by shape.
    ///
    /// Which bytes of LW_RECORD_SHAPE_BYTES records are undecoded, lw_coverage.undecoded says
    value: u32,
    /// by shape
    extent: u32,

    pub const header_name = "lw_record";
    pub const sorted = [_][]const u8{};
};

pub const Item = extern struct {
    /// a number or an oid
    value: u32,
    /// how it is written
    kind: ItemKind,

    pub const header_name = "lw_item";
    pub const sorted = [_][]const u8{};
};

pub const TypePool = extern struct {
    /// the section
    section: SectionRow,
    /// its types, in pool order
    types: refs.Run(Table.type, Type),
    /// how many rows follow those: base types nested inside typedefs
    nested_count: u32,
    /// the top-level list, each entry a type index of this pool
    top_types: refs.Run(Table.word, Word),
    /// how the pool is written
    grammar: TypeGrammar,

    pub const header_name = "lw_type_pool";
    pub const sorted = [_][]const u8{};
};

pub const Type = extern struct {
    /// the type code
    code: u8,
    /// the flag byte, without the has-label bit, which has_label holds
    flags: u8,
    /// what it holds beyond its code; follows from code
    shape: TypeShape,
    /// 1 when the type carries a label, which may be empty; the flag byte says so apart from the label's
    /// length
    has_label: refs.Flag(u8),
    /// the label the type carries, which may be empty
    label: refs.TextSpan,
    /// by shape
    a: u32,
    /// by shape
    b: u32,
    /// by shape
    c: u32,
    /// by shape
    words: refs.Run(Table.word, Word),
    /// by shape
    texts: refs.Run(Table.text, Text),
    /// by shape
    extra_words: refs.Run(Table.word, Word),
    /// the part of the body the reader does not read
    rest: refs.BytesSpan,

    pub const header_name = "lw_type";
    pub const sorted = [_][]const u8{};
};

pub const TypeMap = extern struct {
    /// the section
    section: SectionRow,
    /// how its entries name their types
    form: TypeMapForm,
    /// the pool its entries index: the file's pool, or in the inline form the section's own; LW_NONE in
    /// the indexed form when the document holds no VCTP pool
    pool: TypePoolRow,
    /// indexed form: the top-level position its first entry describes, counted from 1
    first_position: u32,
    /// its entries
    entries: refs.Run(Table.type_map_entry, TypeMapEntry),

    pub const header_name = "lw_type_map";
    pub const sorted = [_][]const u8{};
};

pub const TypeMapEntry = extern struct {
    /// LW_TYPE_MAP_FORM_INDEXED: a top-level position, counted from 1, always the map's first_position
    /// plus the entry's place in the map.
    ///
    /// LW_TYPE_MAP_FORM_INLINE: a type index, counted from 0
    type_index: u32,
    /// how its value is stored
    flags: TypeMapFlags,

    pub const header_name = "lw_type_map_entry";
    pub const sorted = [_][]const u8{};
};

pub const HeapTypeList = extern struct {
    /// the section
    section: SectionRow,
    /// how it is written
    form: HeapTypeListForm,
    /// by form
    a: u32,
    /// by form
    b: u32,
    /// the section's own pool, or LW_NONE
    pool: TypePoolRow,
    /// by form
    words: refs.Run(Table.word, Word),
    /// the part of the body the reader does not read
    rest: refs.BytesSpan,

    pub const header_name = "lw_heap_type_list";
    pub const sorted = [_][]const u8{};
};

pub const DataSpace = extern struct {
    /// the section
    section: SectionRow,
    /// its default values
    slots: refs.Run(Table.data_slot, DataSlot),
    /// what follows the last value the reader could measure
    rest: refs.BytesSpan,

    pub const header_name = "lw_data_space";
    pub const sorted = [_][]const u8{};
};

pub const DataSlot = extern struct {
    /// the entry it is the value of
    entry: TypeMapEntryRow,
    /// the bytes between the previous value and this one
    rest: refs.BytesSpan,
    /// the flattened value; for a cluster entry that stores only some of its members, those members
    /// flattened end to end
    value: refs.BytesSpan,

    pub const header_name = "lw_data_slot";
    pub const sorted = [_][]const u8{};
};

pub const LinkList = extern struct {
    /// the section
    section: SectionRow,
    /// the list's version word
    version: u16,
    /// 1 when qualified_name and the words below are present in the file
    has_library: refs.Flag(u16),
    /// the four characters at the root of the list
    root: u32,
    /// the file's own qualified name: the LabVIEW libraries that own it, outermost first, then its name,
    /// joined by ':'
    qualified_name: refs.TextSpan,
    /// numbers; role not known
    words: refs.Run(Table.word, Word),
    /// its links
    links: refs.Run(Table.link, Link),
    /// what follows the last link the reader could read
    rest: refs.BytesSpan,

    pub const header_name = "lw_link_list";
    pub const sorted = [_][]const u8{};
};

pub const Link = extern struct {
    /// the link's kind, such as IUVI for a VI the file calls
    kind: u32,
    /// its whole body, in file order
    parts: refs.Run(Table.link_part, LinkPart),

    pub const header_name = "lw_link";
    pub const sorted = [_][]const u8{};
};

pub const LinkPart = extern struct {
    /// how it is written
    kind: LinkPartKind,
    /// which piece of the kind's grammar it is
    slot: LinkSlot,
    /// by kind
    value: u32,
    /// by kind
    extent: u32,
    /// by kind: a path's body, or a text
    bytes: refs.BytesSpan,
    /// bytes the grammar steps over
    rest: refs.BytesSpan,

    pub const header_name = "lw_link_part";
    pub const sorted = [_][]const u8{};
};

pub const TextBlock = extern struct {
    /// the section
    section: SectionRow,
    /// how it is written
    form: TextForm,
    /// by form
    value: u32,
    /// by form
    text: refs.TextSpan,
    /// by form
    texts: refs.Run(Table.text, Text),
    /// by form
    words: refs.Run(Table.word, Word),
    /// how many zero bytes follow the text
    slack: u32,
    /// what follows the structure the form describes
    rest: refs.BytesSpan,

    pub const header_name = "lw_text_block";
    pub const sorted = [_][]const u8{};
};

pub const NumberBlock = extern struct {
    /// the section
    section: SectionRow,
    /// how it is written
    form: NumberForm,
    /// by form
    value: u32,
    /// the numbers
    words: refs.Run(Table.word, Word),
    /// by form
    records: refs.Run(Table.number_record, NumberRecord),
    /// what follows the numbers the form describes
    rest: refs.BytesSpan,

    pub const header_name = "lw_number_block";
    pub const sorted = [_][]const u8{};
};

pub const NumberRecord = extern struct {
    /// the first word.
    ///
    /// LW_NUMBER_FORM_RECORDS: never less than the previous record's. LW_NUMBER_FORM_SCOPES: the word
    /// after the lead; zero after LW_NUMBER_SCOPE_CLOSE
    word: u32,
    /// LW_NUMBER_FORM_RECORDS: the second word.
    ///
    /// LW_NUMBER_FORM_SCOPES: zero
    unknown_4: u32,
    /// LW_NUMBER_FORM_RECORDS: the byte after the two words.
    ///
    /// LW_NUMBER_FORM_SCOPES: zero
    unknown_8: u8,
    /// LW_NUMBER_FORM_SCOPES: the lead.
    ///
    /// LW_NUMBER_FORM_RECORDS: LW_NUMBER_SCOPE_NONE
    scope: NumberScope,
    /// zero
    reserved: u16,

    pub const header_name = "lw_number_record";
    pub const sorted = [_][]const u8{};
};

pub const Digest = extern struct {
    /// the section
    section: SectionRow,
    /// how it is written
    form: DigestForm,
    /// LW_DIGEST_FORM_VERSIONED: the version word
    version: u32,
    /// the first 16-byte digest
    digest: refs.BytesSpan,
    /// the second 16-byte digest; empty when the section holds one
    second: refs.BytesSpan,
    /// the third 16-byte digest; empty when the section holds fewer
    third: refs.BytesSpan,
    /// what follows the third digest
    rest: refs.BytesSpan,

    pub const header_name = "lw_digest";
    pub const sorted = [_][]const u8{};
};

pub const Version = extern struct {
    /// the section
    section: SectionRow,
    /// the version word: the major version as a BCD byte in bits 24 to 31, the minor in bits 20 to 23, the
    /// patch in bits 16 to 19, a stage byte in bits 8 to 15 and a build byte in bits 0 to 7
    version: u32,
    /// the region code
    region: u16,
    /// zero
    reserved: u16,
    /// the version as text
    version_text: refs.TextSpan,
    /// the record's second text, after the version text
    info_text: refs.TextSpan,
    /// what follows the two texts
    rest: refs.BytesSpan,

    pub const header_name = "lw_version";
    pub const sorted = [_][]const u8{};
};

pub const SaveRecord = extern struct {
    /// the section
    section: SectionRow,
    /// a version word, laid out as lw_version.version, whose patch digit is 0.
    ///
    /// It is not the full version that saved the file, which the row lw_summary.version_row names holds
    version: u32,
    /// settings and status bits
    status_flags: ViStatusFlags,
    /// option bits
    option_flags: ViOptionFlags,
    /// further option bits
    flags_12: u32,
    /// state bits, some with a role not known
    state_flags: ViStateFlags,
    /// a word
    unknown_28: u32,
    /// the execution system
    execution_system: ViExecutionSystem,
    /// the front panel's grid size
    panel_grid: u32,
    /// the block diagram's grid size
    diagram_grid: u32,
    /// a half-word
    unknown_16: u16,
    /// window bits, some with a role not known
    window_flags: ViWindowFlags,
    /// the toolbar buttons hidden, and bits with a role not known
    hidden_button_flags: ViHiddenButtonFlags,
    /// front-panel bits, some with a role not known
    panel_flags: ViPanelFlags,
    /// the execution priority
    priority: ViPriority,
    /// the kind of VI
    kind: ViKind,
    /// the region code of the LabVIEW version that saved the file, as the version section of id 4 gives it
    region: u16,
    /// the style of new controls
    control_style: ViControlStyle,
    /// a word, observed to be zero or four printable characters
    unknown_40: u32,
    /// the same word again
    unknown_44: u32,
    /// a word
    unknown_48: u32,
    /// 16 bytes: a version-4 GUID, in Microsoft's byte order or in big-endian order, or 16 zero bytes, in
    /// every file but a few
    unknown_52: refs.BytesSpan,
    /// 16 bytes of the same form as unknown_52
    unknown_80: refs.BytesSpan,
    /// the 16-byte digest at offset 96; empty when the record ends there
    digest_96: refs.BytesSpan,
    /// which of the fields below follow digest_96
    tail_form: SaveTailForm,
    /// the word at offset 112
    unknown_112: u32,
    /// the word at offset 116
    unknown_116: u32,
    /// LW_SAVE_TAIL_FORM_GUID_BYTE: the byte at offset 136.
    ///
    /// LW_SAVE_TAIL_FORM_GUID_WORDS and LW_SAVE_TAIL_FORM_DIGEST: the word there
    unknown_136: u32,
    /// the word at offset 140
    unknown_140: u32,
    /// the 16 bytes at offset 120, of the same form as unknown_52
    unknown_120: refs.BytesSpan,
    /// LW_SAVE_TAIL_FORM_DIGEST: the 16 bytes at offset 144, a digest.
    ///
    /// Some records are observed to hold the MD5 digest of no bytes, and others 16 zero bytes
    digest_144: refs.BytesSpan,
    /// LW_SAVE_TAIL_FORM_OTHER: what follows digest_96
    rest: refs.BytesSpan,

    pub const header_name = "lw_save_record";
    pub const sorted = [_][]const u8{};
};

pub const History = extern struct {
    /// the section
    section: SectionRow,
    /// the record's format
    format_version: u32,
    /// history bits
    flags: u32,
    /// the revision number
    revision: u32,
    /// a word
    zero_12: u32,
    /// a word
    zero_28: u32,
    /// a word
    zero_32: u32,
    /// the top of a rectangle
    unknown_rect_top: i16,
    /// the left of that rectangle
    unknown_rect_left: i16,
    /// the bottom of that rectangle
    unknown_rect_bottom: i16,
    /// the right of that rectangle
    unknown_rect_right: i16,
    /// a word
    unknown_16: u32,
    /// a word
    unknown_36: u32,

    pub const header_name = "lw_history";
    pub const sorted = [_][]const u8{};
};

pub const FontTable = extern struct {
    /// the section
    section: SectionRow,
    /// the table's format
    version: u16,
    /// the platform that saved it; LW_TEXT_ENCODING_BASIS_PLATFORM reads it
    platform: u16,
    /// how many of the leading fonts are predefined
    predefined_slots: u16,
    /// zero
    reserved: u16,
    /// its fonts
    fonts: refs.Run(Table.font, Font),
    /// what follows the names
    rest: refs.BytesSpan,

    pub const header_name = "lw_font_table";
    pub const sorted = [_][]const u8{};
};

pub const Font = extern struct {
    /// where its name lies, from the start of the body; 0 when it has none
    name_offset: u32,
    /// the point size
    size: u16,
    /// bits
    unknown_6: u8,
    /// style bits
    style: u8,
    /// the weight
    weight: u16,
    /// the pixel size it renders at
    resolved_size: u16,
    /// a metric
    unknown_12: u16,
    /// a metric
    unknown_14: u16,
    /// the font's name; empty when it has none
    name: refs.TextSpan,

    pub const header_name = "lw_font";
    pub const sorted = [_][]const u8{};
};

pub const TypeRef = extern struct {
    /// the section
    section: SectionRow,
    /// how it names the type
    form: TypeRefForm,
    /// LW_TYPE_REF_FORM_INDEX: the top-level position, counted from 1, in the document's one VCTP pool
    index: u32,
    /// LW_TYPE_REF_FORM_POOL: the section's own pool; otherwise LW_NONE
    pool: TypePoolRow,
    /// LW_TYPE_REF_FORM_PREFIXED: the bytes after the length
    rest: refs.BytesSpan,

    pub const header_name = "lw_type_ref";
    pub const sorted = [_][]const u8{};
};

pub const Icon = extern struct {
    /// the section
    section: SectionRow,
    /// bits per pixel: 8, 4 or 1
    depth: u32,
    /// the pixels: 32 * 32 * depth / 8 bytes.
    ///
    /// At 1 bit the pixels are packed most significant bit first, 1 black and 0 white. At 8 bits each byte
    /// is an index into the classic Macintosh 256-color system palette. At 4 bits each nibble is an index
    /// into a palette that is not established
    pixels: refs.BytesSpan,

    pub const header_name = "lw_icon";
    pub const sorted = [_][]const u8{};
};

pub const Image = extern struct {
    /// the section
    section: SectionRow,
    /// how it is written
    form: ImageForm,
    /// the width the head records
    width: u16,
    /// the height the head records
    height: u16,
    /// bits per pixel
    depth: u16,
    /// not LW_IMAGE_FORM_HEADER: the half-word at offset 16
    unknown_16: u16,
    /// the raster's size in bytes; another value before a PNG image
    pixel_bytes: i32,
    /// the PNG forms: the PNG image; otherwise LW_NONE
    picture: PictureRow,
    /// not LW_IMAGE_FORM_HEADER: the word at offset 12, the number of bytes after it
    length_12: u32,
    /// not LW_IMAGE_FORM_HEADER: the word at offset 18, the number of bytes after it
    length_18: u32,
    /// not LW_IMAGE_FORM_HEADER: the word at offset 40
    unknown_40: u32,
    /// not LW_IMAGE_FORM_HEADER: the half-word at offset 44
    unknown_44: u16,
    /// LW_IMAGE_FORM_PADDED_PNG: the half-word at offset 46
    unknown_46: u16,
    /// LW_IMAGE_FORM_HEADER: the 6 bytes after the geometry
    head: refs.BytesSpan,
    /// LW_IMAGE_FORM_RASTER: width * height * depth / 8 bytes of pixels, whose channel order and row
    /// padding are not established
    pixels: refs.BytesSpan,
    /// what follows the PNG image or the pixels
    rest: refs.BytesSpan,

    pub const header_name = "lw_image";
    pub const sorted = [_][]const u8{};
};

pub const Picture = extern struct {
    /// the section
    section: SectionRow,
    /// which format it is
    form: PictureForm,
    /// the width of the image, or of an MNG frame
    width: u32,
    /// the height of the image, or of an MNG frame
    height: u32,
    /// MNG: ticks per second
    ticks_per_second: u32,
    /// MNG: the layer count its header states
    layer_count: u32,
    /// MNG: the frame count its header states
    frame_count: u32,
    /// MNG: the play time
    play_time: u32,
    /// MNG: the simplicity profile
    simplicity_profile: u32,
    /// PNG: the bit depth
    bit_depth: u16,
    /// PNG: the color type
    color_type: u16,
    /// PNG: the compression method
    compression: u16,
    /// PNG: the filter method
    filter: u16,
    /// PNG: the interlace method
    interlace: u16,
    /// zero
    reserved: u16,
    /// its chunks, the end chunk last
    chunks: refs.Run(Table.picture_chunk, PictureChunk),
    /// what follows the end chunk
    rest: refs.BytesSpan,

    pub const header_name = "lw_picture";
    pub const sorted = [_][]const u8{};
};

pub const PictureChunk = extern struct {
    /// the chunk type
    type: u32,
    /// the chunk's data; the file holds its checksum
    data: refs.BytesSpan,

    pub const header_name = "lw_picture_chunk";
    pub const sorted = [_][]const u8{};
};

pub const Code = extern struct {
    /// the section
    section: SectionRow,
    /// how it is written
    form: CodeForm,
    /// the target architecture
    architecture: u32,
    /// the word at offset 0; in LW_CODE_FORM_REGIONS, an offset that lies in a region
    unknown_0: u32,
    /// the word at offset 8: where the regions end, and where the fixup table begins in
    /// LW_CODE_FORM_REGIONS and the entries in LW_CODE_FORM_LISTS
    table_at: u32,
    /// the word at offset 12
    unknown_12: u32,
    /// the word at offset 16
    unknown_16: u32,
    /// LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at offset 24
    unknown_24: u32,
    /// LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at offset 28
    unknown_28: u32,
    /// LW_CODE_FORM_REGIONS: how many zero bytes lie between the header and the first region.
    ///
    /// LW_CODE_FORM_LISTS: how many lie between the pages and the trailer
    fill: u32,
    /// LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS: the word after "CODE"
    trailer_unknown_4: u32,
    /// LW_CODE_FORM_LISTS: how many zero bytes lie between trailer_unknown_4 and the trailer's offset, a
    /// multiple of four
    trailer_fill: u32,
    /// LW_CODE_FORM_LISTS: 1 when the trailer ends with a count of texts, 0 when it ends with the
    /// trailer's offset
    counted: u32,
    /// its regions, in file order
    regions: refs.Run(Table.code_region, CodeRegion),
    /// the imports of its fixup table, in file order
    imports: refs.Run(Table.code_import, CodeImport),
    /// the trailer's texts, printable ASCII; role not known
    texts: refs.Run(Table.text, Text),
    /// LW_CODE_FORM_LISTS: the list at table_at, eight bytes an entry: an offset word into the region and
    /// two half-words (role not known).
    ///
    /// The entry whose offset word is 1 closes the list and is its last
    entries: refs.BytesSpan,
    /// LW_CODE_FORM_LISTS: a half-word count of 64 KiB pages, then for each page a half-word count and
    /// that many half-word offsets in it; each offset is the place of an address word in the region whose
    /// value is an offset into the region
    pages: refs.BytesSpan,
    /// LW_CODE_FORM_IMAGE: what follows the header
    rest: refs.BytesSpan,

    pub const header_name = "lw_code";
    pub const sorted = [_][]const u8{};
};

pub const CodeRegion = extern struct {
    /// where it begins in the section
    offset: u32,
    /// machine code and data for the section's architecture
    bytes: refs.BytesSpan,
    /// the fixups the table lists after this region's offset.
    ///
    /// Each one's unknown_8 word, added to that offset, does not pass the fixup table
    fixups: refs.Run(Table.code_fixup, CodeFixup),

    pub const header_name = "lw_code_region";
    pub const sorted = [_][]const u8{};
};

pub const CodeImport = extern struct {
    /// the first half-word
    unknown_0: u16,
    /// the second half-word
    unknown_2: u16,
    /// its fixups
    fixups: refs.Run(Table.code_fixup, CodeFixup),

    pub const header_name = "lw_code_import";
    pub const sorted = [_][]const u8{};
};

pub const CodeFixup = extern struct {
    /// the first half-word.
    ///
    /// In i386 sections, a fixup whose unknown_0 is 2 lies right after a byte 0xE8, the x86 call opcode
    unknown_0: u16,
    /// the region the place lies in: its place among the section's regions, counted from 0
    region: u16,
    /// where the place lies, from the start of that region
    offset: u32,
    /// the third word; lw_code_region.fixups bounds it
    unknown_8: u32,

    pub const header_name = "lw_code_fixup";
    pub const sorted = [_][]const u8{};
};

pub const TagStore = extern struct {
    /// the section
    section: SectionRow,
    /// which kind of store it is
    form: TagStoreForm,
    /// how its values are framed
    value_framing: TagValueFraming,
    /// LW_TAG_STORE_FORM_DIAGRAM: an oid and a tag count per object, two words each
    objects: refs.Run(Table.word, Word),
    /// its tags
    entries: refs.Run(Table.tag_entry, TagEntry),
    /// what follows the last entry
    rest: refs.BytesSpan,

    pub const header_name = "lw_tag_store";
    pub const sorted = [_][]const u8{};
};

pub const TagEntry = extern struct {
    /// the tag's name
    name: refs.TextSpan,
    /// the value, when the reader frames it; otherwise LW_NONE
    variant: VariantRow,
    /// the value, framed as its store says, when the reader does not frame it
    value: refs.BytesSpan,

    pub const header_name = "lw_tag_entry";
    pub const sorted = [_][]const u8{};
};

pub const Variant = extern struct {
    /// the section
    section: SectionRow,
    /// the version word, laid out as lw_version.version
    version: u32,
    /// its types and top-level list: a pool of grammar LW_TYPE_GRAMMAR_VARIANT
    pool: TypePoolRow,
    /// an attribute's name; empty for a variant that is not an attribute
    name: refs.TextSpan,
    /// the value of the one top-level type, flattened by it; empty when the list is empty
    data: refs.BytesSpan,
    /// when the top-level type's code is 0x30, a string, and one of its bytes is below 0x20 other than
    /// tab, line feed and carriage return: the string's bytes after its length word, which `data` then
    /// holds alone, unless an icon edit frames them; empty otherwise
    classed: refs.BytesSpan,
    /// the icon edit that frames the string's bytes after its length word, for a value of the tag
    /// NI_IconEditor that the reader frames; otherwise LW_NONE
    icon_edit: IconEditRow,
    /// its attributes, none of which has attributes of its own
    attributes: refs.Run(Table.variant, Variant),

    pub const header_name = "lw_variant";
    pub const sorted = [_][]const u8{};
};

pub const IconEdit = extern struct {
    /// the version, in ASCII, before the carriage return
    version: refs.TextSpan,
    /// the parts of the qualified name of its class
    class_name_parts: refs.Run(Table.text, Text),
    /// the major part of the class version
    class_major: u16,
    /// the minor part of the class version
    class_minor: u16,
    /// the fix part of the class version
    class_fix: u16,
    /// the build part of the class version
    class_build: u16,
    /// the first half-word of the object's data
    data_unknown_0: u16,
    /// the second half-word of the object's data
    data_unknown_2: u16,
    /// the path's type half-word
    path_type: u32,
    /// the path's components
    path_components: refs.Run(Table.text, Text),
    /// the picture after the path, as picture drawing instructions
    composite: refs.BytesSpan,
    /// its layers, in file order
    layers: refs.Run(Table.icon_layer, IconLayer),
    /// the four texts after the layers; role not known
    texts: refs.Run(Table.text, Text),
    /// the four words after the texts; role not known
    words: refs.Run(Table.word, Word),
    /// the font name
    font: refs.TextSpan,
    /// the five bytes after the font name, one per row; role not known
    end_bytes: refs.Run(Table.word, Word),

    pub const header_name = "lw_icon_edit";
    pub const sorted = [_][]const u8{};
};

pub const IconLayer = extern struct {
    /// the parts of the qualified name of its class
    class_name_parts: refs.Run(Table.text, Text),
    /// the major part of the class version
    class_major: u16,
    /// the minor part of the class version
    class_minor: u16,
    /// the fix part of the class version
    class_fix: u16,
    /// the build part of the class version
    class_build: u16,
    /// the first signed word of its data
    unknown_0: i32,
    /// the second signed word of its data
    unknown_4: i32,
    /// the layer's name
    name: refs.TextSpan,
    /// the first byte after the name
    end_unknown_0: u8,
    /// the second byte after the name
    end_unknown_1: u8,
    /// the half-word after those two bytes
    end_unknown_2: u16,
    /// how its picture is read
    picture_form: IconPictureForm,
    /// the top of the rectangle the pixels fill
    rect_top: i16,
    /// the left of the rectangle the pixels fill
    rect_left: i16,
    /// the bottom of the rectangle the pixels fill
    rect_bottom: i16,
    /// the right of the rectangle the pixels fill
    rect_right: i16,
    /// bits per pixel
    depth: u16,
    /// the half-word at offset 28 of the instruction
    picture_unknown_28: u16,
    /// the word at offset 20 of the instruction
    picture_unknown_20: u32,
    /// the word at offset 24 of the instruction
    picture_unknown_24: u32,
    /// the pixels, whose row layout is not established
    pixels: refs.BytesSpan,
    /// LW_ICON_PICTURE_FORM_MASKED: what follows the pixels
    mask: refs.BytesSpan,
    /// LW_ICON_PICTURE_FORM_OTHER: the whole picture
    picture: refs.BytesSpan,

    pub const header_name = "lw_icon_layer";
    pub const sorted = [_][]const u8{};
};

pub const Print = extern struct {
    /// the section
    section: SectionRow,
    /// a word
    zero_0: u32,
    /// a word: 1 or 0x01000000
    unknown_4: u32,
    /// a word
    zero_16: u32,
    /// a word
    zero_24: u32,
    /// how many pixels make a point
    pixels_per_point: f32,
    /// the top margin
    margin_top: f32,
    /// the left margin
    margin_left: f32,
    /// the bottom margin
    margin_bottom: f32,
    /// the right margin
    margin_right: f32,
    /// a float: one half
    unknown_116: f32,
    /// the printable area's height in pixels
    printable_height_pixels: u16,
    /// the printable area's width in pixels
    printable_width_pixels: u16,
    /// the printable area's height in points
    printable_height_points: u16,
    /// the printable area's width in points
    printable_width_points: u16,
    /// the printable area's height in points, a second time
    printable_height_points_again: u16,
    /// the printable area's width in points, a second time
    printable_width_points_again: u16,
    /// a word
    unknown_8: u32,
    /// a word
    unknown_12: u32,
    /// a word
    unknown_36: u32,
    /// a big-endian word
    unknown_40: u32,
    /// a big-endian word
    unknown_44: u32,
    /// a word
    unknown_76: u32,
    /// a word
    unknown_80: u32,
    /// a word
    unknown_84: u32,
    /// a word
    unknown_88: u32,
    /// a word
    unknown_108: u32,
    /// the big-endian u32 words after the record
    extra_words: refs.Run(Table.word, Word),

    pub const header_name = "lw_print";
    pub const sorted = [_][]const u8{};
};

pub const Metafile = extern struct {
    /// the section
    section: SectionRow,
    /// the left of the bounds, in device units
    bounds_left: i32,
    /// the top of the bounds, in device units
    bounds_top: i32,
    /// the right of the bounds, in device units
    bounds_right: i32,
    /// the bottom of the bounds, in device units
    bounds_bottom: i32,
    /// the left of the frame, in hundredths of a millimeter
    frame_left: i32,
    /// the top of the frame, in hundredths of a millimeter
    frame_top: i32,
    /// the right of the frame, in hundredths of a millimeter
    frame_right: i32,
    /// the bottom of the frame, in hundredths of a millimeter
    frame_bottom: i32,
    /// the version the header states
    version: u32,
    /// the size the header states
    file_bytes: u32,
    /// the record count the header states
    header_record_count: u32,
    /// the number of handles the header states
    handle_count: u16,
    /// zero
    reserved: u16,
    /// the length of the description
    description_length: u32,
    /// the offset of the description
    description_offset: u32,
    /// the number of palette entries
    palette_entries: u32,
    /// the reference device's width
    device_width: u32,
    /// the reference device's height
    device_height: u32,
    /// the reference device's width in millimeters
    device_width_mm: u32,
    /// the reference device's height in millimeters
    device_height_mm: u32,
    /// the rest of the header record
    header_rest: refs.BytesSpan,
    /// its records, the end record last
    records: refs.Run(Table.metafile_record, MetafileRecord),
    /// what follows the end record
    rest: refs.BytesSpan,

    pub const header_name = "lw_metafile";
    pub const sorted = [_][]const u8{};
};

pub const MetafileRecord = extern struct {
    /// the record type
    type: u32,
    /// the part of the record's parameters that is not read
    rest: refs.BytesSpan,
    /// the fixed fields of a bitmap record or a public comment record, or all of a record read as words
    words: refs.Run(Table.word, Word),
    /// a bitmap record's DIB header and color table, which its words place; empty when it has none
    bitmap_info: refs.BytesSpan,
    /// a bitmap record's DIB pixels, which its words place; empty when it has none
    bits: refs.BytesSpan,
    /// the Windows metafile that a public comment record's words place; empty when it has none
    windows_metafile: refs.BytesSpan,

    pub const header_name = "lw_metafile_record";
    pub const sorted = [_][]const u8{};
};

pub const TextRecord = extern struct {
    /// the section
    section: SectionRow,
    /// a word
    unknown_8: u32,
    /// the background color as 0x00RRGGBB
    background: u32,
    /// a word
    zero_36: u32,
    /// the top of a rectangle
    rect_top: i16,
    /// the left of that rectangle
    rect_left: i16,
    /// the bottom of that rectangle
    rect_bottom: i16,
    /// the right of that rectangle
    rect_right: i16,
    /// the word at offset 0
    unknown_0: u32,
    /// the word at offset 4
    unknown_4: u32,
    /// the word at offset 20
    unknown_20: u32,
    /// the word at offset 24
    unknown_24: u32,
    /// the word at offset 28
    unknown_28: u32,
    /// the word at offset 32
    unknown_32: u32,
    /// the word at offset 44
    unknown_44: u32,
    /// the word at offset 48
    unknown_48: u32,
    /// the word at offset 52
    unknown_52: u32,
    /// the word at offset 56
    unknown_56: u32,
    /// the word at offset 60
    unknown_60: u32,
    /// the word at offset 64
    unknown_64: u32,
    /// the word at offset 68
    unknown_68: u32,
    /// its runs, each a u32 length and the text
    runs: refs.Run(Table.text, Text),

    pub const header_name = "lw_text_record";
    pub const sorted = [_][]const u8{};
};

pub const CHeap = extern struct {
    /// the section
    section: SectionRow,
    /// the records of the stream
    records: refs.Run(Table.record, Record),
    /// what follows the last record of the stream the reader could frame
    rest: refs.BytesSpan,
    /// the values of the table, in order
    values: refs.Run(Table.word, Word),

    pub const header_name = "lw_c_heap";
    pub const sorted = [_][]const u8{};
};

pub const Directory = extern struct {
    /// the section
    section: SectionRow,
    /// the word at offset 0
    unknown_0: u32,
    /// the word after adir: the directory's format
    version: u32,
    /// the word at offset 12
    unknown_12: u32,
    /// the word at offset 16
    unknown_16: u32,
    /// its entries
    entries: refs.Run(Table.directory_entry, DirectoryEntry),

    pub const header_name = "lw_directory";
    pub const sorted = [_][]const u8{};
};

pub const DirectoryEntry = extern struct {
    /// the id of the UCRF section that holds the member; the member is the row lw_find(doc, LW_T_SECTION,
    /// ((uint64_t)0x55435246 << 32) | id) gives, 0x55435246 being UCRF
    id: u32,
    /// the member's kind, as lw_file.kind gives it for a member that is a file
    kind: u32,
    /// the member's lw_save_record.version, where the member has one
    version: u32,
    /// the word at offset 12
    unknown_12: u32,
    /// the word at offset 16
    unknown_16: u32,
    /// the word at offset 20
    unknown_20: u32,
    /// the word at offset 24
    unknown_24: u32,
    /// the word at offset 28
    unknown_28: u32,
    /// the member's name, as its UCRF section is named
    name: refs.TextSpan,

    pub const header_name = "lw_directory_entry";
    pub const sorted = [_][]const u8{};
};

pub const Fault = extern struct {
    /// the section
    section: SectionRow,
    /// an offset in the section's inflated body, as lw_fault_reason says; otherwise 0
    at: u32,
    /// why
    reason: FaultReason,

    pub const header_name = "lw_fault";
    pub const sorted = [_][]const u8{};
};

pub const Object = extern struct {
    /// the object id
    oid: u32,
    /// the record that opens it
    record: RecordRow,
    /// its parent, or LW_NONE at the root
    parent: ObjectRow,
    /// one past its last descendant
    end: u32,
    /// its class code, which with `heap` is the key of its row of LW_T_CLASS
    class_code: u16,
    /// the heap it belongs to
    heap: HeapKind,
    /// the role of its class, after the rules that give a role to a class of unknown role
    role: ClassRole,
    /// its objFlags attribute, 0 when it has none
    flags: ObjectFlags,
    /// in the coordinates of its diagram or panel.
    ///
    /// These are the bounds the file records for the object, added to those of its bounded ancestors. A
    /// label's bounds are added to its owner's, and a flat sequence frame holder's to the sequence's. On a
    /// panel: 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root frame
    /// (class 0x4c), the child of lw_summary.panel that holds them. 2. An object of a pane's member list
    /// (list 0x14e) lies at the pane's top left, plus the bounds it records, plus the pane's origin
    /// (attribute 0xd0: top, then left; 0, 0 when absent). In the pane of a cluster, it also adds the tops
    /// and lefts that the pane and its ancestors record, up to the first ancestor that records none. 3. A
    /// free label (class 0xa) of a member list keeps that place. The decorations (class 0x9) and free
    /// labels of an outermost pane's member list also add that pane's recorded top left. Most members so
    /// placed are observed inside their pane; the placement of the others is undecoded. On a diagram: 1.
    /// The bounded objects of a pane's member list (list 0x14e), except its decorations (class 0x9), are
    /// moved together with what they hold, so that the least of their tops and the least of their lefts
    /// are the pane's. Decorations are not moved. 2. Members of panes of 32 by 32 or 16 by 10, observed to
    /// be panes of clusters shown as icons, often lie outside them; the flag that says so is undecoded.
    /// Nothing under a member that lies outside its diagram pane has an lw_draw row. 3. In files saved
    /// before LabVIEW 8.6, a structure's bounds are not added to its children's: they share its space. 4.
    /// An attachment arrow (class 0x177) records bounds relative to the top left of the label whose
    /// attachment reference (0x28a) names it, and these bounds do not apply that. The arrow has no lw_draw
    /// row of its own: the label's LW_DRAW_PART_ARROW row draws it. Document bounds (opcode 0x5f) are not
    /// applied
    bounds_left: i32,
    /// in the coordinates of its diagram or panel.
    ///
    /// These are the bounds the file records for the object, added to those of its bounded ancestors. A
    /// label's bounds are added to its owner's, and a flat sequence frame holder's to the sequence's. On a
    /// panel: 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root frame
    /// (class 0x4c), the child of lw_summary.panel that holds them. 2. An object of a pane's member list
    /// (list 0x14e) lies at the pane's top left, plus the bounds it records, plus the pane's origin
    /// (attribute 0xd0: top, then left; 0, 0 when absent). In the pane of a cluster, it also adds the tops
    /// and lefts that the pane and its ancestors record, up to the first ancestor that records none. 3. A
    /// free label (class 0xa) of a member list keeps that place. The decorations (class 0x9) and free
    /// labels of an outermost pane's member list also add that pane's recorded top left. Most members so
    /// placed are observed inside their pane; the placement of the others is undecoded. On a diagram: 1.
    /// The bounded objects of a pane's member list (list 0x14e), except its decorations (class 0x9), are
    /// moved together with what they hold, so that the least of their tops and the least of their lefts
    /// are the pane's. Decorations are not moved. 2. Members of panes of 32 by 32 or 16 by 10, observed to
    /// be panes of clusters shown as icons, often lie outside them; the flag that says so is undecoded.
    /// Nothing under a member that lies outside its diagram pane has an lw_draw row. 3. In files saved
    /// before LabVIEW 8.6, a structure's bounds are not added to its children's: they share its space. 4.
    /// An attachment arrow (class 0x177) records bounds relative to the top left of the label whose
    /// attachment reference (0x28a) names it, and these bounds do not apply that. The arrow has no lw_draw
    /// row of its own: the label's LW_DRAW_PART_ARROW row draws it. Document bounds (opcode 0x5f) are not
    /// applied
    bounds_top: i32,
    /// in the coordinates of its diagram or panel.
    ///
    /// These are the bounds the file records for the object, added to those of its bounded ancestors. A
    /// label's bounds are added to its owner's, and a flat sequence frame holder's to the sequence's. On a
    /// panel: 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root frame
    /// (class 0x4c), the child of lw_summary.panel that holds them. 2. An object of a pane's member list
    /// (list 0x14e) lies at the pane's top left, plus the bounds it records, plus the pane's origin
    /// (attribute 0xd0: top, then left; 0, 0 when absent). In the pane of a cluster, it also adds the tops
    /// and lefts that the pane and its ancestors record, up to the first ancestor that records none. 3. A
    /// free label (class 0xa) of a member list keeps that place. The decorations (class 0x9) and free
    /// labels of an outermost pane's member list also add that pane's recorded top left. Most members so
    /// placed are observed inside their pane; the placement of the others is undecoded. On a diagram: 1.
    /// The bounded objects of a pane's member list (list 0x14e), except its decorations (class 0x9), are
    /// moved together with what they hold, so that the least of their tops and the least of their lefts
    /// are the pane's. Decorations are not moved. 2. Members of panes of 32 by 32 or 16 by 10, observed to
    /// be panes of clusters shown as icons, often lie outside them; the flag that says so is undecoded.
    /// Nothing under a member that lies outside its diagram pane has an lw_draw row. 3. In files saved
    /// before LabVIEW 8.6, a structure's bounds are not added to its children's: they share its space. 4.
    /// An attachment arrow (class 0x177) records bounds relative to the top left of the label whose
    /// attachment reference (0x28a) names it, and these bounds do not apply that. The arrow has no lw_draw
    /// row of its own: the label's LW_DRAW_PART_ARROW row draws it. Document bounds (opcode 0x5f) are not
    /// applied
    bounds_right: i32,
    /// in the coordinates of its diagram or panel.
    ///
    /// These are the bounds the file records for the object, added to those of its bounded ancestors. A
    /// label's bounds are added to its owner's, and a flat sequence frame holder's to the sequence's. On a
    /// panel: 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root frame
    /// (class 0x4c), the child of lw_summary.panel that holds them. 2. An object of a pane's member list
    /// (list 0x14e) lies at the pane's top left, plus the bounds it records, plus the pane's origin
    /// (attribute 0xd0: top, then left; 0, 0 when absent). In the pane of a cluster, it also adds the tops
    /// and lefts that the pane and its ancestors record, up to the first ancestor that records none. 3. A
    /// free label (class 0xa) of a member list keeps that place. The decorations (class 0x9) and free
    /// labels of an outermost pane's member list also add that pane's recorded top left. Most members so
    /// placed are observed inside their pane; the placement of the others is undecoded. On a diagram: 1.
    /// The bounded objects of a pane's member list (list 0x14e), except its decorations (class 0x9), are
    /// moved together with what they hold, so that the least of their tops and the least of their lefts
    /// are the pane's. Decorations are not moved. 2. Members of panes of 32 by 32 or 16 by 10, observed to
    /// be panes of clusters shown as icons, often lie outside them; the flag that says so is undecoded.
    /// Nothing under a member that lies outside its diagram pane has an lw_draw row. 3. In files saved
    /// before LabVIEW 8.6, a structure's bounds are not added to its children's: they share its space. 4.
    /// An attachment arrow (class 0x177) records bounds relative to the top left of the label whose
    /// attachment reference (0x28a) names it, and these bounds do not apply that. The arrow has no lw_draw
    /// row of its own: the label's LW_DRAW_PART_ARROW row draws it. Document bounds (opcode 0x5f) are not
    /// applied
    bounds_bottom: i32,
    /// 1 when the file records bounds for it; they may be empty, as a wire's are
    has_bounds: refs.Flag(u16),
    /// the kind of data it holds or shows when carries_basis is not LW_CARRIES_BASIS_UNKNOWN; otherwise 0
    carries: u8,
    /// how `carries` is known
    carries_basis: CarriesBasis,
    /// how many objects enclose it
    depth: u32,
    /// its label's text; empty when it has none.
    ///
    /// The text comes from, in order: 1. its own text record (opcode 0x22), as a label object holds; 2.
    /// for a label that names a TRec section by its attribute 0x12d (LabVIEW 8.5 and earlier), that
    /// section's one run; empty when the section holds no run or more than one; 3. for a node, its label
    /// child's text. A control's label is lw_control.label_row. A label the file packs in a number
    /// (attribute 0x22: up to four characters, the first in the highest byte) is the span of those
    /// characters, which the reader adds to the pool after the stored bytes
    label: refs.TextSpan,
    /// its type: its own, else that of the object it stands for; LW_NONE when it has none
    type: TypeRow,
    /// 0x00RRGGBB; LW_NONE when absent or transparent.
    ///
    /// Foreground is the fgColor attribute (0x6f), not the color of a label's text, which is
    /// lw_text_run.color
    colors_background: u32,
    /// 0x00RRGGBB; LW_NONE when absent or transparent.
    ///
    /// Foreground is the fgColor attribute (0x6f), not the color of a label's text, which is
    /// lw_text_run.color
    colors_foreground: u32,
    /// 0x00RRGGBB; LW_NONE when absent or transparent.
    ///
    /// Foreground is the fgColor attribute (0x6f), not the color of a label's text, which is
    /// lw_text_run.color
    colors_content: u32,
    /// 0x00RRGGBB; LW_NONE when absent or transparent.
    ///
    /// Foreground is the fgColor attribute (0x6f), not the color of a label's text, which is
    /// lw_text_run.color
    colors_chrome: u32,

    pub const header_name = "lw_object";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        oid: u32,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u32, @bitCast(k.oid))) << 0;
            return v;
        }
    };

    /// The key of the row of class that `class_code` names, with `heap`.
    pub fn classKey(r: @This()) Class.Key {
        return .{ .code = r.class_code, .heap = r.heap };
    }
};

pub const Reference = extern struct {
    /// the object that refers
    owner: ObjectRow,
    /// the record that refers
    record: RecordRow,
    /// the oid it names
    target_oid: u32,
    /// the object with that oid, or LW_NONE when no object has it
    target: ObjectRow,
    /// the record's id, as lw_record.id; LW_T_ATTRIBUTE documents it
    record_id: u32,

    pub const header_name = "lw_reference";
    pub const sorted = [_][]const u8{};
};

pub const Extent = extern struct {
    /// the table of the stored row
    table: Table,
    /// an index into lw_describe(table)->fields, or LW_NO_FIELD for the row as a whole
    field_index: u16,
    /// the stored row
    row: u32,
    /// where it starts in the LW_EMIT_FORM_INFLATED emission
    at: u32,
    /// how many bytes it takes
    len: u32,

    pub const header_name = "lw_extent";
    pub const sorted = [_][]const u8{};
};

pub const Node = extern struct {
    /// its object
    object: ObjectRow,
    /// what it is
    kind: NodeKind,
    /// by kind: a primResID, or a row of LW_T_LINK, LW_T_STRUCTURE, LW_T_CONSTANT, LW_T_CONTROL,
    /// LW_T_TERMINAL or LW_T_IMAGE; LW_NONE when it has none
    what: u32,
    /// LW_NODE_KIND_PRIMITIVE: the word that selects which of its forms is drawn, 0 when it has one form;
    /// 0 for other kinds
    variant: u32,
    /// LW_NODE_KIND_BORDER: which data it works on; LW_BORDER_KIND_OTHER for other kinds
    border: BorderKind,
    /// the frame that most closely encloses it; for a node with `inside`, it may be a frame of that node's
    /// inner diagram
    frame: FrameRow,
    /// the node whose own inner diagram it is part of; LW_NONE for a node of the main diagram.
    ///
    /// Being inside such a node does not hide a node
    inside: NodeRow,
    /// its terminals, in the order it holds them
    terminals: refs.Run(Table.terminal, Terminal),
    /// LW_NODE_KIND_FOREIGN_CALL: the symbol it calls
    text: refs.TextSpan,
    /// LW_NODE_KIND_FOREIGN_CALL: the shared library, as a path body
    path: refs.BytesSpan,
    /// how `path` is rooted
    path_base: PathBase,
    /// the components of `path`, outermost first
    path_components: refs.Run(Table.derived_text, DerivedText),
    /// the root of the heap it is in
    diagram: ObjectRow,

    pub const header_name = "lw_node";
    pub const sorted = [_][]const u8{"object"};
};

pub const Terminal = extern struct {
    /// the terminal's object, the one wire ends name
    object: ObjectRow,
    /// the node that owns it
    node: NodeRow,
    /// its place among the node's terminals, counted from 0.
    ///
    /// On a sub-VI call, the slot of the callee's connector pane it stands for. A terminal for a slot the
    /// callee leaves unused is observed to have an empty name and the void type
    index: u32,
    /// the wire attached to it, or LW_NONE
    wire: WireRow,
    /// the object its dcoRef attribute names, or LW_NONE
    stands_for: ObjectRow,
    /// its object's type, else the type of the part that draws it (its first child); LW_NONE when neither
    /// has one.
    ///
    /// On a call's terminal of a LabVIEW class type: the class on the caller's wire, which may differ from
    /// the class the callee's slot declares
    type: TypeRow,
    /// whether it gives or takes the wire's value.
    ///
    /// The first rule that applies decides: 1. it stands for an indicator, or its objFlags has
    /// LW_OBJECT_FLAG_SINK: a sink; 2. it stands for a control, or part_flags has
    /// LW_OBJECT_FLAG_INDICATOR: a source; 3. its objFlags has LW_OBJECT_FLAG_INPUT: a sink; 4. it is a
    /// constant's terminal: a source; 5. part_flags is not 0: a sink; 6. it is the only end of its wire
    /// that is not a sink: a source; 7. otherwise LW_DIRECTION_UNKNOWN. Rules 2 and 5 rest on an observed
    /// reading of part_flags
    direction: Direction,
    /// what part it plays
    role: TerminalRole,
    /// which of `attach` and `rect` hold values, and how a tunnel or condition acts
    flags: TerminalFlags,
    /// zero
    reserved: u8,
    /// the terminal it works with: the other side of a shift register or in-place pair, or the tunnel a
    /// condition decides; LW_NONE when it has none
    pair: TerminalRow,
    /// the frame it faces: for a terminal on a structure's border, the frame its inner side is in;
    /// otherwise its node's frame
    frame: FrameRow,
    /// the tunnel, shift register or other border object of a structure that this terminal is one side of;
    /// LW_NONE when it is not on a border
    border: ObjectRow,
    /// the objFlags of the part that draws it, 0 when it has none
    part_flags: ObjectFlags,
    /// the code of the picture drawn for it: its termBMPs attribute, else that of the part that draws it,
    /// else that of its `border` object; LW_NONE when it has none
    glyph: u32,
    /// the name of the cluster member or parameter it carries; empty when none
    name: refs.TextSpan,
    /// in diagram coordinates, when flags has LW_TERMINAL_FLAG_HAS_ATTACH.
    ///
    /// The center of `rect`, moved 4 toward the inside of its loop for a shift register; for a terminal of
    /// a built-in function with no rect, the point LW_T_PRIMITIVE_TERMINAL gives on its icon. A wire need
    /// not be drawn to it: the drawn end is in the wire's lw_wire_end
    attach_x: i32,
    /// in diagram coordinates, when flags has LW_TERMINAL_FLAG_HAS_ATTACH.
    ///
    /// The center of `rect`, moved 4 toward the inside of its loop for a shift register; for a terminal of
    /// a built-in function with no rect, the point LW_T_PRIMITIVE_TERMINAL gives on its icon. A wire need
    /// not be drawn to it: the drawn end is in the wire's lw_wire_end
    attach_y: i32,
    /// the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT
    rect_left: i32,
    /// the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT
    rect_top: i32,
    /// the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT
    rect_right: i32,
    /// the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT
    rect_bottom: i32,

    pub const header_name = "lw_terminal";
    pub const sorted = [_][]const u8{"node"};
};

pub const Wire = extern struct {
    /// its signal object, which stands for the whole wire; the wire objects (class 0x1d) under it hold its
    /// parts
    object: ObjectRow,
    /// the type code the wire records.
    ///
    /// For a scalar code, type_code and `dimensions` describe the whole type
    type_code: u8,
    /// how many array dimensions surround that type
    dimensions: u8,
    /// how its route was placed
    route_fidelity: RouteFidelity,
    /// which of type_code and dimensions the wire records, and whether its ends disagree
    flags: WireFlags,
    /// the depth the wire records beside its type code, from which `dimensions` follows
    type_depth: u8,
    /// zero
    reserved_1: u8,
    /// zero
    reserved_2: u16,
    /// its type, taken from its ends, the source first, each end's object typed as lw_terminal.type is;
    /// LW_NONE when no end has a type that fits the wire
    type: TypeRow,
    /// the frame that most closely encloses it
    frame: FrameRow,
    /// the node whose own inner diagram it is part of, or LW_NONE
    inside: NodeRow,
    /// a number shared by the wires that carry one value.
    ///
    /// Wires joined through tunnels, or that meet at a point or on a terminal, share a net, but not
    /// through a terminal with LW_TERMINAL_FLAG_AUTO_INDEX, nor at a point on such a terminal
    net: u32,
    /// the net's type: from any wire of it that has a `type`, else from the end that drives one of its
    /// wires, else from any end; LW_NONE when nothing says
    net_type: TypeRow,
    /// the kind of data in the net, as lw_object.carries of the terminal that drives it; 0 when not known,
    /// which is also the key of the void type code
    net_carries: u8,
    /// zero
    reserved_3: u8,
    /// zero
    reserved_4: u16,
    /// what holds of the whole net
    net_flags: NetFlags,
    /// the end that gives the wire's value: its only end that is not a sink; else its only end that is a
    /// source; LW_NONE when it has neither
    source: WireEndRow,
    /// its ends, in record order
    ends: refs.Run(Table.wire_end, WireEnd),
    /// its straight runs
    segments: refs.Run(Table.wire_segment, WireSegment),

    pub const header_name = "lw_wire";
    pub const sorted = [_][]const u8{"object"};
};

pub const WireEnd = extern struct {
    /// the wire it is an end of
    wire: WireRow,
    /// the terminal it names, or LW_NONE when it names none
    terminal: TerminalRow,
    /// the object it names, or LW_NONE when no object has that oid
    object: ObjectRow,
    /// the oid it names
    object_oid: u32,
    /// the type this end says flows, read as lw_wire.type is; LW_NONE when it says nothing that fits the
    /// wire
    type: TypeRow,
    /// which of `anchor` and `meets` hold rectangles, and whether the face the wire heads for lies behind
    /// its last turn
    flags: WireEndFlags,
    /// the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor_left: i32,
    /// the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor_top: i32,
    /// the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor_right: i32,
    /// the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor_bottom: i32,
    /// the small box on it where the wire arrives
    meets_left: i32,
    /// the small box on it where the wire arrives
    meets_top: i32,
    /// the small box on it where the wire arrives
    meets_right: i32,
    /// the small box on it where the wire arrives
    meets_bottom: i32,
    /// the wire segment whose point is this end's drawn end, or LW_NONE
    segment: WireSegmentRow,
    /// 0 when that point is the segment's `from`, 1 when it is its `to`
    segment_point: u32,
    /// how the drawn end was placed
    placement: EndPlacement,
    /// steps of -1, 0 or 1, the direction the wire travels as it arrives here
    heading_x: i32,
    /// steps of -1, 0 or 1, the direction the wire travels as it arrives here
    heading_y: i32,

    pub const header_name = "lw_wire_end";
    pub const sorted = [_][]const u8{};
};

pub const WireSegment = extern struct {
    /// in diagram coordinates
    from_x: i32,
    /// in diagram coordinates
    from_y: i32,
    /// in diagram coordinates
    to_x: i32,
    /// in diagram coordinates
    to_y: i32,
    /// how the wire forks at `from`
    from_junction: Junction,
    /// how the wire forks at `to`
    to_junction: Junction,

    pub const header_name = "lw_wire_segment";
    pub const sorted = [_][]const u8{};
};

pub const Structure = extern struct {
    /// its object
    object: ObjectRow,
    /// what kind of structure it is
    kind: StructureKind,
    /// its frames, in order
    frames: refs.Run(Table.frame, Frame),
    /// the frame the diagram shows, or LW_NONE.
    ///
    /// A flat sequence shows all its frames, whatever this names. Whether an object is drawn, its lw_draw
    /// rows alone say
    shown: FrameRow,
    /// the frame taken when no case matches, or LW_NONE
    default_frame: FrameRow,
    /// what its selector label shows; empty when it has none.
    ///
    /// The case frames of files saved by LabVIEW 8 and 9 hold no selector values in the form the reader
    /// reads; for them this label, the shown frame's selector, is all that is decoded
    label: refs.TextSpan,

    pub const header_name = "lw_structure";
    pub const sorted = [_][]const u8{"object"};
};

pub const Frame = extern struct {
    /// its object
    object: ObjectRow,
    /// the structure it is a frame of; LW_NONE for the top frame of a diagram, which every diagram has
    structure: StructureRow,
    /// its place among the structure's frames, counted from 0
    index: u32,
    /// the selector values that choose it
    ranges: refs.Run(Table.case_range, CaseRange),
    /// what holds of the frame
    flags: FrameFlags,

    pub const header_name = "lw_frame";
    pub const sorted = [_][]const u8{"structure"};
};

pub const CaseRange = extern struct {
    /// the low end
    low: i32,
    /// the high end
    high: i32,
    /// how the low end is bounded
    low_bound: Bound,
    /// how the high end is bounded
    high_bound: Bound,
    /// how the value is written
    text_form: CaseTextForm,
    /// the string, or the low end of a range of strings
    text: refs.TextSpan,
    /// the high end of a range of strings; empty for a single string
    high_text: refs.TextSpan,
    /// its place in the structure's list of ranges as the file holds it, counted from 0
    order: u32,

    pub const header_name = "lw_case_range";
    pub const sorted = [_][]const u8{};
};

pub const Constant = extern struct {
    /// the object it belongs to, or LW_NONE: 1.
    ///
    /// a diagram constant: the constant node's object, which has no bounds; exactly one of its children
    /// has bounds; 2. a control's default value: the control's data container, lw_control.object; 3. the
    /// k-th member of a cluster that has an object: the object named by the k-th reference of the member
    /// list (0x55) of the cluster's first cluster display (class 0x53); 4. an element of an array, or a
    /// member of a cluster that has no object: LW_NONE
    object: ObjectRow,
    /// its type, or LW_NONE when it has none
    type: TypeRow,
    /// how its value is held
    kind: ConstantKind,
    /// zero
    reserved_1: u8,
    /// zero
    reserved_2: u16,
    /// for an array: the index, counted from 0, of the element its display starts at, from the
    /// arrayElementValue attribute of the array index group of its array object; 0 when it has none
    first_shown: u32,
    /// an integer or boolean value
    integer: i64,
    /// a floating-point value; for an extended-precision value (type code 0x0b), the nearest double, while
    /// `raw` is exact
    number: f64,
    /// a text, or a path body
    text: refs.TextSpan,
    /// the flattened value as the file holds it; empty when the file holds it as a number.
    ///
    /// After a value whose every byte is zero, the file holds one more byte 0x00, for a reason not
    /// established; `raw` leaves that byte out of a value read by its type. A constant with no constValue
    /// attribute (0x26c), as files of LabVIEW 8.0 to 9.0 hold, holds the data slot its tdOffset attribute
    /// (0x127) names (see lw_data_slot)
    raw: refs.BytesSpan,
    /// the label shown beside it; empty when it has none
    label: refs.TextSpan,
    /// how it is shown: the characters its formatStyle attribute (0x74) packs in a number, as
    /// lw_object.label holds such a label; empty when it has none.
    ///
    /// A format string, when it has one, is a row of LW_T_OBJECT_TEXT
    format: refs.TextSpan,
    /// the elements of an array, the members of a cluster or the parts of a complex number, in the order
    /// the file holds them
    elements: refs.Run(Table.constant, Constant),
    /// the size of each dimension of an array
    dimensions: refs.Run(Table.derived_word, DerivedWord),
    /// for a path: its components, outermost first
    path_components: refs.Run(Table.derived_text, DerivedText),
    /// for a path: how it is rooted
    path_base: PathBase,
    /// zero
    reserved_3: u32,
    /// for a timestamp: the part of a second, in units of 2^-64 s
    fraction: u64,

    pub const header_name = "lw_constant";
    pub const sorted = [_][]const u8{};
};

pub const Control = extern struct {
    /// its data container
    object: ObjectRow,
    /// the object that draws it, or LW_NONE.
    ///
    /// Its description and tip strip (LW_OBJECT_TEXT_KIND_HELP, LW_OBJECT_TEXT_KIND_TIP) are rows of this
    /// object, never of `object`
    display: ObjectRow,
    /// its type, or LW_NONE
    type: TypeRow,
    /// its slot on the connector pane, counted from 0: the index of a member of the view of
    /// lw_summary.connector, taken from the control's conNum attribute (0x044).
    ///
    /// 0 when it has no conNum and is the only such control of the panel. LW_NONE when: 1. its conNum is
    /// 255, matches no member, or is shared with another control; 2. it has no typeDesc attribute (0x13a);
    /// 3. the connector is not a function type
    pane_index: u32,
    /// 1 for an indicator, 0 for a control
    indicator: refs.Flag(u8),
    /// which of minimum and maximum it has
    flags: ControlFlags,
    /// zero
    reserved: u16,
    /// the items of an enum or ring; of a boolean, the texts of its button (1, 2 or 4 of them).
    ///
    /// The values of a ring's items are its list 0x1ea (ring_values), one record per item in item order: a
    /// number, or for a ring of type DBL (code 0x0a) eight bytes holding the double. A ring without that
    /// list has its item indices as values, and an enum never has one
    items: refs.Run(Table.derived_text, DerivedText),
    /// the node that stands for it on the diagram, or LW_NONE
    terminal_node: NodeRow,
    /// its minimum, when flags has LW_CONTROL_FLAG_HAS_MINIMUM
    minimum: f64,
    /// its maximum, when flags has LW_CONTROL_FLAG_HAS_MAXIMUM
    maximum: f64,
    /// its label: the label of `display` whose partRole attribute is 16, else that of a child of `object`;
    /// LW_NONE when it has none.
    ///
    /// The text is the label object's lw_object.label
    label_row: LabelRow,
    /// its default value, a row of LW_T_CONSTANT whose object is `object`, read by `type`; LW_NONE when
    /// the file stores none, and the value is then the default value of its type.
    ///
    /// It comes from the defaultData attribute (0x25a) of `object`; in a file saved before LabVIEW 10.0
    /// without one, from the data slot that its tdOffset attribute (0x127) names (see lw_data_slot). An
    /// array within it has no element rows: its elements are in its raw
    default_value: ConstantRow,

    pub const header_name = "lw_control";
    pub const sorted = [_][]const u8{"object"};
};

pub const Draw = extern struct {
    /// the object drawn
    object: ObjectRow,
    /// how it is drawn
    flags: DrawFlags,
    /// which part of the object
    part: DrawPart,
    /// what is drawn.
    ///
    /// The object's bounds, except where the flags say the row draws something else of the object. For an
    /// object under a constant whose shown label lies inside its bounds: the box or parts beside that
    /// label
    rect_left: i32,
    /// what is drawn.
    ///
    /// The object's bounds, except where the flags say the row draws something else of the object. For an
    /// object under a constant whose shown label lies inside its bounds: the box or parts beside that
    /// label
    rect_top: i32,
    /// what is drawn.
    ///
    /// The object's bounds, except where the flags say the row draws something else of the object. For an
    /// object under a constant whose shown label lies inside its bounds: the box or parts beside that
    /// label
    rect_right: i32,
    /// what is drawn.
    ///
    /// The object's bounds, except where the flags say the row draws something else of the object. For an
    /// object under a constant whose shown label lies inside its bounds: the box or parts beside that
    /// label
    rect_bottom: i32,
    /// for a wire-terminal square: the wire whose color it takes; for a wire's signal object: that wire;
    /// otherwise LW_NONE
    wire: WireRow,
    /// for a glyph: the code of the picture drawn, as lw_terminal.glyph; otherwise LW_NONE
    glyph: u32,
    /// for an arrow: the object it points at; otherwise LW_NONE
    target: ObjectRow,
    /// for an arrow, what it points at
    target_rect_left: i32,
    /// for an arrow, what it points at
    target_rect_top: i32,
    /// for an arrow, what it points at
    target_rect_right: i32,
    /// for an arrow, what it points at
    target_rect_bottom: i32,

    pub const header_name = "lw_draw";
    pub const sorted = [_][]const u8{};
};

pub const DerivedWord = extern struct {
    /// one number of a list that a row owns
    value: u32,

    pub const header_name = "lw_word";
    pub const sorted = [_][]const u8{};
};

pub const DerivedText = extern struct {
    /// one text of a list that a row owns
    text: refs.TextSpan,

    pub const header_name = "lw_text";
    pub const sorted = [_][]const u8{};
};

pub const LinkName = extern struct {
    /// the parts of the name, outermost first; none when the link has no name.
    ///
    /// For a link of kind DyOM: the name of the LabVIEW class, whose last part is the last component of
    /// the link's path, a name ending in .lvclass; where the link has no name, that component names the
    /// class. The method's name is the LW_LINK_PART_KIND_TEXT part of slot LW_LINK_SLOT_MEMBER_NAME, which
    /// equals the label of the node that calls it
    texts: refs.Run(Table.text, Text),

    pub const header_name = "lw_link_name";
    pub const sorted = [_][]const u8{};
};

pub const LinkPath = extern struct {
    /// the link it is a path of
    link: LinkRow,
    /// the link part that holds the path
    link_part: LinkPartRow,
    /// how it is rooted
    path_base: PathBase,
    /// its components, outermost first
    components: refs.Run(Table.derived_text, DerivedText),
    /// 1 when it lies under the vi.lib folder of a LabVIEW installation: its first component is the vi.lib
    /// marker
    in_vi_lib: refs.Flag(u32),

    pub const header_name = "lw_link_path";
    pub const sorted = [_][]const u8{"link"};
};

pub const TypeView = extern struct {
    /// this type with every typedef around it removed; its own row when it is no typedef
    resolved: TypeRow,
    /// for an array (after `resolved`): its element type; otherwise LW_NONE
    element: TypeRow,
    /// for a cluster or a function (after `resolved`): its members or parameters, in order
    members: refs.Run(Table.type_member, TypeMember),
    /// what kind of well-known type it is
    flags: TypeViewFlags,
    /// the type pool that holds the type, or LW_NONE
    pool: TypePoolRow,

    pub const header_name = "lw_type_view";
    pub const sorted = [_][]const u8{};
};

pub const TypeMember = extern struct {
    /// its type, or LW_NONE when the index the file holds names no type
    type: TypeRow,
    /// for a parameter of a function: its flag word as the function's trailer holds it; 0 for a member of
    /// a cluster, and when the trailer is not read
    flags: ParameterFlags,

    pub const header_name = "lw_type_member";
    pub const sorted = [_][]const u8{};
};

pub const Summary = extern struct {
    /// the file's name, as the file records it; empty for a library (LVAR)
    name: refs.TextSpan,
    /// its window title; empty when it has none, and for a library
    title: refs.TextSpan,
    /// the version of LabVIEW that saved the file, or LW_NONE
    version_row: VersionRow,
    /// the LabVIEW libraries that own the file, outermost first.
    ///
    /// For a document nested in a VI: the VI's libraries, then the VI's name, then the text "Instance"
    libraries: refs.Run(Table.derived_text, DerivedText),
    /// the root of its main block diagram, or LW_NONE
    diagram: ObjectRow,
    /// the root of its main front panel, or LW_NONE
    panel: ObjectRow,
    /// the code page its texts are taken to be in
    text_encoding: TextEncoding,
    /// why the reader takes that code page
    text_encoding_basis: TextEncodingBasis,
    /// the type its CONP section names.
    ///
    /// For a file whose save record's kind is not LW_VI_KIND_CONTROL, LW_VI_KIND_GLOBAL or
    /// LW_VI_KIND_POLYMORPHIC, it is a function type: the members of its view (LW_T_TYPE_VIEW) are the
    /// slots of the connector pane, in order. For those three kinds it is not a function type and resolves
    /// to none. LW_NONE when the file has no CONP section that names a type, and for a library
    connector: TypeRow,

    pub const header_name = "lw_summary";
    pub const sorted = [_][]const u8{};
};

pub const Utf8Text = extern struct {
    /// the text as the file holds it
    source: refs.BytesSpan,
    /// the same text in UTF-8
    utf8: refs.BytesSpan,

    pub const header_name = "lw_utf8_text";
    pub const sorted = [_][]const u8{"source"};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        source: refs.BytesSpan,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, (@as(u64, k.source.at) << 32 | k.source.len)) << 0;
            return v;
        }
    };
};

pub const Coverage = extern struct {
    /// the section
    section: SectionRow,
    /// the length of its body, inflated; for a section that holds a file, the length of that file's
    /// LW_EMIT_FORM_INFLATED emission
    inflated_len: u32,
    /// how many of those bytes are undecoded.
    ///
    /// These count: 1. the bytes of every field of type LW_FIELD_TYPE_UNDECODED; 2. the bytes of an
    /// LW_RECORD_SHAPE_BYTES record whose id has no row of LW_T_ATTRIBUTE, or one of value kind
    /// LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER; 3. the bytes of a defaultData record (attribute
    /// 0x25a) from which no control's default value of a kind other than LW_CONSTANT_KIND_UNDECODED was
    /// read. A value is read only when the walk of its type takes all of its bytes, the one 0x00 after an
    /// all-zero value included. A value read only in part, such as a cluster with a member the reader
    /// cannot read, is LW_CONSTANT_KIND_UNDECODED, and all its bytes count. A data slot's value is framed
    /// by its entry's type and does not count. For a section that holds a file, the sum of the inner
    /// document's counts, at most `inflated_len`
    undecoded: u32,
    /// where its stored bytes start in the bytes lw_parse was given, after the section's length word,
    /// counting lw_file.image_at.
    ///
    /// For a document from lw_open, the offset in its section's inflated body. 0 for a document an edit
    /// made
    stored_at: u32,
    /// how many stored bytes it has: its body, or for a compressed section the inflated length word and
    /// the zlib stream (see lw_file); 0 for a document an edit made
    stored_len: u32,

    pub const header_name = "lw_coverage";
    pub const sorted = [_][]const u8{"section"};
};

pub const ObjectText = extern struct {
    /// the object the text belongs to, after the rules that hand a text to the object it describes
    object: ObjectRow,
    /// what the text is
    kind: ObjectTextKind,
    /// the text
    text: refs.TextSpan,

    pub const header_name = "lw_object_text";
    pub const sorted = [_][]const u8{"object"};
};

pub const Label = extern struct {
    /// the label
    object: ObjectRow,
    /// the object it labels: the label object's parent, never LW_NONE
    owner: ObjectRow,
    /// how it is shown
    flags: LabelFlags,
    /// the font of its first run, or LW_NONE
    font: FontRow,
    /// its font runs
    runs: refs.Run(Table.text_run, TextRun),
    /// its partRole attribute (0x0df); LW_NONE when it has none, which is observed mostly on free labels,
    /// those a diagram frame or a pane holds.
    ///
    /// 16: its owner's label. 82: its caption, which comes first where an owner has both. Other values are
    /// observed, and their meaning is not established
    part_role: u32,

    pub const header_name = "lw_label";
    pub const sorted = [_][]const u8{"object"};
};

pub const TextRun = extern struct {
    /// the character the run begins at, counted from 0
    start: u32,
    /// its font, or LW_NONE when the run names a font the table lacks
    font: FontRow,
    /// its textColor attribute (0x29) as 0x00RRGGBB; LW_NONE when absent.
    ///
    /// A value whose high byte is 0x01 is held as the file holds it, and its meaning is not established
    color: u32,

    pub const header_name = "lw_text_run";
    pub const sorted = [_][]const u8{};
};

pub const Tag = extern struct {
    /// the section tag; the key
    tag: u32,
    /// the table that usually holds the head row of a section with this tag; lw_section.body_table says
    /// which table does
    body_table: Table,
    /// zero
    reserved: u16,
    /// its name
    name: refs.CatalogSpan,
    /// what its sections hold
    doc: refs.CatalogSpan,

    pub const header_name = "lw_tag";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        tag: u32,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u32, @bitCast(k.tag))) << 0;
            return v;
        }
    };
};

pub const Class = extern struct {
    /// the class code; with `heap` above it, (heap << 16) | code is the key
    code: u16,
    /// the heap the code belongs to
    heap: HeapKind,
    /// the part its objects play in the tree
    role: ClassRole,
    /// how sure the reader is of the name
    standing: Standing,
    /// zero
    reserved: u16,
    /// the name as a person reads it: "case structure"
    name: refs.CatalogSpan,
    /// the name as a program uses it, lower case with underscores, unique within the heap and unchanged
    /// between versions of the reader: "case_structure"
    key: refs.CatalogSpan,

    pub const header_name = "lw_class";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        code: u16,
        heap: HeapKind,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u16, @bitCast(k.code))) << 0;
            v |= @as(u64, @as(u8, @backingInt(k.heap))) << 16;
            return v;
        }
    };
};

pub const Attribute = extern struct {
    /// the record id; with `id_space` above it, (space << 16) | id is the key
    id: u16,
    /// the id space
    id_space: IdSpace,
    /// how to read the record's value
    value_kind: ValueKind,
    /// how sure the reader is of the name
    standing: Standing,
    /// its name
    name: refs.CatalogSpan,

    pub const header_name = "lw_attribute";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        id: u16,
        id_space: IdSpace,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u16, @bitCast(k.id))) << 0;
            v |= @as(u64, @as(u16, @backingInt(k.id_space))) << 16;
            return v;
        }
    };
};

pub const TypeCode = extern struct {
    /// the type code; the key
    code: u8,
    /// the bytes of one flattened value of the code, big-endian; 0 where the code fixes none
    width: u8,
    /// what kind of number its values are
    numeric_kind: NumericKind,
    /// what kind of data it stands for
    family: TypeFamily,
    /// its name
    name: refs.CatalogSpan,

    pub const header_name = "lw_type_code";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        code: u8,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u8, @bitCast(k.code))) << 0;
            return v;
        }
    };
};

pub const RefnumKind = extern struct {
    /// the code; the key
    code: u32,
    /// its name
    name: refs.CatalogSpan,

    pub const header_name = "lw_named_code";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        code: u32,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u32, @bitCast(k.code))) << 0;
            return v;
        }
    };
};

pub const MeasureFlavor = extern struct {
    /// the code; the key
    code: u32,
    /// its name
    name: refs.CatalogSpan,

    pub const header_name = "lw_named_code";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        code: u32,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u32, @bitCast(k.code))) << 0;
            return v;
        }
    };
};

pub const Primitive = extern struct {
    /// the primResID attribute; the key
    id: u32,
    /// its name
    name: refs.CatalogSpan,
    /// how the name is known
    name_basis: NameBasis,

    pub const header_name = "lw_primitive";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        id: u32,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u32, @bitCast(k.id))) << 0;
            return v;
        }
    };
};

pub const PrimitiveTerminal = extern struct {
    /// a key of LW_T_PRIMITIVE; or, when by_class is 1, the class code of a diagram node
    id: u32,
    /// the lw_terminal.index of the terminal, counted from 0
    terminal_index: u16,
    /// 1 when id is a class code
    by_class: refs.Flag(u16),
    /// of the icon
    size_width: i16,
    /// of the icon
    size_height: i16,
    /// from the icon's left top; LW_NOT_MEASURED on an axis that was not measured
    offset_x: i16,
    /// from the icon's left top; LW_NOT_MEASURED on an axis that was not measured
    offset_y: i16,

    pub const header_name = "lw_primitive_terminal";
    pub const sorted = [_][]const u8{"id"};
};

pub const RuleInfo = extern struct {
    /// the rule; the key
    rule: Rule,
    /// the table whose rows it applies to; LW_NO_TABLE for a rule that the rows of every table obey
    table: u16,
    /// zero
    reserved: u32,
    /// its name
    name: refs.CatalogSpan,
    /// what it says
    doc: refs.CatalogSpan,

    pub const header_name = "lw_rule_info";
    pub const sorted = [_][]const u8{};

    /// The parts of the key `lw_find` matches, part 1 first.
    pub const Key = struct {
        rule: Rule,

        /// The key as `lw_find` takes it: part 1 in the lowest bits.
        pub fn packed64(k: Key) u64 {
            var v: u64 = 0;
            v |= @as(u64, @as(u16, @backingInt(k.rule))) << 0;
            return v;
        }
    };
};

pub const EnumValue = extern struct {
    /// the enumeration, as lw_field.values names it: "lw_record_shape"
    type: refs.CatalogSpan,
    /// the value's name after its enumeration's prefix, in lower case: "object" for
    /// LW_RECORD_SHAPE_OBJECT; for lw_sentinel, the name after LW_: "none"
    name: refs.CatalogSpan,
    /// the value's comment in this header, or empty
    doc: refs.CatalogSpan,
    /// the value; a negative value as its bits
    value: u32,
    /// 1 when the enumeration's values are bits to be combined
    is_flag: refs.Flag(u32),

    pub const header_name = "lw_enum_value";
    pub const sorted = [_][]const u8{};
};

pub fn Row(comptime t: Table) type {
    return switch (t) {
        .file => File,
        .section => Section,
        .@"opaque" => Opaque,
        .deviation => Deviation,
        .word => Word,
        .text => Text,
        .heap => Heap,
        .record => Record,
        .item => Item,
        .type_pool => TypePool,
        .type => Type,
        .type_map => TypeMap,
        .type_map_entry => TypeMapEntry,
        .heap_type_list => HeapTypeList,
        .data_space => DataSpace,
        .data_slot => DataSlot,
        .link_list => LinkList,
        .link => Link,
        .link_part => LinkPart,
        .text_block => TextBlock,
        .number_block => NumberBlock,
        .number_record => NumberRecord,
        .digest => Digest,
        .version => Version,
        .save_record => SaveRecord,
        .history => History,
        .font_table => FontTable,
        .font => Font,
        .type_ref => TypeRef,
        .icon => Icon,
        .image => Image,
        .picture => Picture,
        .picture_chunk => PictureChunk,
        .code => Code,
        .code_region => CodeRegion,
        .code_import => CodeImport,
        .code_fixup => CodeFixup,
        .tag_store => TagStore,
        .tag_entry => TagEntry,
        .variant => Variant,
        .icon_edit => IconEdit,
        .icon_layer => IconLayer,
        .print => Print,
        .metafile => Metafile,
        .metafile_record => MetafileRecord,
        .text_record => TextRecord,
        .c_heap => CHeap,
        .directory => Directory,
        .directory_entry => DirectoryEntry,
        .fault => Fault,
        .object => Object,
        .reference => Reference,
        .extent => Extent,
        .node => Node,
        .terminal => Terminal,
        .wire => Wire,
        .wire_end => WireEnd,
        .wire_segment => WireSegment,
        .structure => Structure,
        .frame => Frame,
        .case_range => CaseRange,
        .constant => Constant,
        .control => Control,
        .draw => Draw,
        .derived_word => DerivedWord,
        .derived_text => DerivedText,
        .link_name => LinkName,
        .link_path => LinkPath,
        .type_view => TypeView,
        .type_member => TypeMember,
        .summary => Summary,
        .utf8_text => Utf8Text,
        .coverage => Coverage,
        .object_text => ObjectText,
        .label => Label,
        .text_run => TextRun,
        .tag => Tag,
        .class => Class,
        .attribute => Attribute,
        .type_code => TypeCode,
        .refnum_kind => RefnumKind,
        .measure_flavor => MeasureFlavor,
        .primitive => Primitive,
        .primitive_terminal => PrimitiveTerminal,
        .rule_info => RuleInfo,
        .enum_value => EnumValue,
    };
}

pub const plain = struct {
    pub const Span = extern struct {
        at: u32 = 0,
        len: u32 = 0,

        pub const empty: Span = .{};
    };

    pub const File = extern struct {
        kind: u32 = 0,
        creator: u32 = 0,
        format: u16 = 0,
        wrapper: u16 = 0,
        image_at: u32 = 0,
    };

    pub const Section = extern struct {
        tag: u32 = 0,
        id: i32 = 0,
        name: Span = .empty,
        data_order: u32 = 0,
        name_order: u32 = std.math.maxInt(u32),
        compressed: u16 = 0,
        body_table: u16 = 0,
        body: u32 = 0,
    };

    pub const Opaque = extern struct {
        bytes: Span = .empty,
    };

    pub const Deviation = extern struct {
        rule: u16 = 0,
        table: u16 = 0,
        row: u32 = 0,
        bytes: Span = .empty,
    };

    pub const Word = extern struct {
        value: u32 = 0,
    };

    pub const Text = extern struct {
        text: Span = .empty,
    };

    pub const Heap = extern struct {
        section: u32 = std.math.maxInt(u32),
        records_first: u32 = 0,
        records_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const Record = extern struct {
        end: u32 = 0,
        id: u16 = 0,
        shape: u8 = 0,
        flags: u8 = 0,
        value: u32 = 0,
        extent: u32 = 0,
    };

    pub const Item = extern struct {
        value: u32 = 0,
        kind: u32 = 0,
    };

    pub const TypePool = extern struct {
        section: u32 = std.math.maxInt(u32),
        types_first: u32 = 0,
        types_count: u32 = 0,
        nested_count: u32 = 0,
        top_types_first: u32 = 0,
        top_types_count: u32 = 0,
        grammar: u32 = 0,
    };

    pub const Type = extern struct {
        code: u8 = 0,
        flags: u8 = 0,
        shape: u8 = 0,
        has_label: bool = false,
        label: Span = .empty,
        a: u32 = 0,
        b: u32 = 0,
        c: u32 = 0,
        words_first: u32 = 0,
        words_count: u32 = 0,
        texts_first: u32 = 0,
        texts_count: u32 = 0,
        extra_words_first: u32 = 0,
        extra_words_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const TypeMap = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        pool: u32 = std.math.maxInt(u32),
        first_position: u32 = 0,
        entries_first: u32 = 0,
        entries_count: u32 = 0,
    };

    pub const TypeMapEntry = extern struct {
        type_index: u32 = 0,
        flags: u32 = 0,
    };

    pub const HeapTypeList = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        a: u32 = 0,
        b: u32 = 0,
        pool: u32 = std.math.maxInt(u32),
        words_first: u32 = 0,
        words_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const DataSpace = extern struct {
        section: u32 = std.math.maxInt(u32),
        slots_first: u32 = 0,
        slots_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const DataSlot = extern struct {
        entry: u32 = std.math.maxInt(u32),
        rest: Span = .empty,
        value: Span = .empty,
    };

    pub const LinkList = extern struct {
        section: u32 = std.math.maxInt(u32),
        version: u16 = 0,
        has_library: u16 = 0,
        root: u32 = 0,
        qualified_name: Span = .empty,
        words_first: u32 = 0,
        words_count: u32 = 0,
        links_first: u32 = 0,
        links_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const Link = extern struct {
        kind: u32 = 0,
        parts_first: u32 = 0,
        parts_count: u32 = 0,
    };

    pub const LinkPart = extern struct {
        kind: u16 = 0,
        slot: u16 = 0,
        value: u32 = 0,
        extent: u32 = 0,
        bytes: Span = .empty,
        rest: Span = .empty,
    };

    pub const TextBlock = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        value: u32 = 0,
        text: Span = .empty,
        texts_first: u32 = 0,
        texts_count: u32 = 0,
        words_first: u32 = 0,
        words_count: u32 = 0,
        slack: u32 = 0,
        rest: Span = .empty,
    };

    pub const NumberBlock = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        value: u32 = 0,
        words_first: u32 = 0,
        words_count: u32 = 0,
        records_first: u32 = 0,
        records_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const NumberRecord = extern struct {
        word: u32 = 0,
        unknown_4: u32 = 0,
        unknown_8: u8 = 0,
        scope: u8 = 0,
        reserved: u16 = 0,
    };

    pub const Digest = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        version: u32 = 0,
        digest: Span = .empty,
        second: Span = .empty,
        third: Span = .empty,
        rest: Span = .empty,
    };

    pub const Version = extern struct {
        section: u32 = std.math.maxInt(u32),
        version: u32 = 0,
        region: u16 = 0,
        reserved: u16 = 0,
        version_text: Span = .empty,
        info_text: Span = .empty,
        rest: Span = .empty,
    };

    pub const SaveRecord = extern struct {
        section: u32 = std.math.maxInt(u32),
        version: u32 = 0,
        status_flags: u32 = 0,
        option_flags: u32 = 0,
        flags_12: u32 = 0,
        state_flags: u32 = 0,
        unknown_28: u32 = 0,
        execution_system: i32 = 0,
        panel_grid: u32 = 0,
        diagram_grid: u32 = 0,
        unknown_16: u16 = 0,
        window_flags: u16 = 0,
        hidden_button_flags: u16 = 0,
        panel_flags: u16 = 0,
        priority: u16 = 0,
        kind: u16 = 0,
        region: u16 = 0,
        control_style: u16 = 0,
        unknown_40: u32 = 0,
        unknown_44: u32 = 0,
        unknown_48: u32 = 0,
        unknown_52: Span = .empty,
        unknown_80: Span = .empty,
        digest_96: Span = .empty,
        tail_form: u32 = 0,
        unknown_112: u32 = 0,
        unknown_116: u32 = 0,
        unknown_136: u32 = 0,
        unknown_140: u32 = 0,
        unknown_120: Span = .empty,
        digest_144: Span = .empty,
        rest: Span = .empty,
    };

    pub const History = extern struct {
        section: u32 = std.math.maxInt(u32),
        format_version: u32 = 0,
        flags: u32 = 0,
        revision: u32 = 0,
        zero_12: u32 = 0,
        zero_28: u32 = 0,
        zero_32: u32 = 0,
        unknown_rect_top: i16 = 0,
        unknown_rect_left: i16 = 0,
        unknown_rect_bottom: i16 = 0,
        unknown_rect_right: i16 = 0,
        unknown_16: u32 = 0,
        unknown_36: u32 = 0,
    };

    pub const FontTable = extern struct {
        section: u32 = std.math.maxInt(u32),
        version: u16 = 0,
        platform: u16 = 0,
        predefined_slots: u16 = 0,
        reserved: u16 = 0,
        fonts_first: u32 = 0,
        fonts_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const Font = extern struct {
        name_offset: u32 = 0,
        size: u16 = 0,
        unknown_6: u8 = 0,
        style: u8 = 0,
        weight: u16 = 0,
        resolved_size: u16 = 0,
        unknown_12: u16 = 0,
        unknown_14: u16 = 0,
        name: Span = .empty,
    };

    pub const TypeRef = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        index: u32 = 0,
        pool: u32 = std.math.maxInt(u32),
        rest: Span = .empty,
    };

    pub const Icon = extern struct {
        section: u32 = std.math.maxInt(u32),
        depth: u32 = 0,
        pixels: Span = .empty,
    };

    pub const Image = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        width: u16 = 0,
        height: u16 = 0,
        depth: u16 = 0,
        unknown_16: u16 = 0,
        pixel_bytes: i32 = 0,
        picture: u32 = std.math.maxInt(u32),
        length_12: u32 = 0,
        length_18: u32 = 0,
        unknown_40: u32 = 0,
        unknown_44: u16 = 0,
        unknown_46: u16 = 0,
        head: Span = .empty,
        pixels: Span = .empty,
        rest: Span = .empty,
    };

    pub const Picture = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        width: u32 = 0,
        height: u32 = 0,
        ticks_per_second: u32 = 0,
        layer_count: u32 = 0,
        frame_count: u32 = 0,
        play_time: u32 = 0,
        simplicity_profile: u32 = 0,
        bit_depth: u16 = 0,
        color_type: u16 = 0,
        compression: u16 = 0,
        filter: u16 = 0,
        interlace: u16 = 0,
        reserved: u16 = 0,
        chunks_first: u32 = 0,
        chunks_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const PictureChunk = extern struct {
        type: u32 = 0,
        data: Span = .empty,
    };

    pub const Code = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        architecture: u32 = 0,
        unknown_0: u32 = 0,
        table_at: u32 = 0,
        unknown_12: u32 = 0,
        unknown_16: u32 = 0,
        unknown_24: u32 = 0,
        unknown_28: u32 = 0,
        fill: u32 = 0,
        trailer_unknown_4: u32 = 0,
        trailer_fill: u32 = 0,
        counted: u32 = 0,
        regions_first: u32 = 0,
        regions_count: u32 = 0,
        imports_first: u32 = 0,
        imports_count: u32 = 0,
        texts_first: u32 = 0,
        texts_count: u32 = 0,
        entries: Span = .empty,
        pages: Span = .empty,
        rest: Span = .empty,
    };

    pub const CodeRegion = extern struct {
        offset: u32 = 0,
        bytes: Span = .empty,
        fixups_first: u32 = 0,
        fixups_count: u32 = 0,
    };

    pub const CodeImport = extern struct {
        unknown_0: u16 = 0,
        unknown_2: u16 = 0,
        fixups_first: u32 = 0,
        fixups_count: u32 = 0,
    };

    pub const CodeFixup = extern struct {
        unknown_0: u16 = 0,
        region: u16 = 0,
        offset: u32 = 0,
        unknown_8: u32 = 0,
    };

    pub const TagStore = extern struct {
        section: u32 = std.math.maxInt(u32),
        form: u32 = 0,
        value_framing: u32 = 0,
        objects_first: u32 = 0,
        objects_count: u32 = 0,
        entries_first: u32 = 0,
        entries_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const TagEntry = extern struct {
        name: Span = .empty,
        variant: u32 = std.math.maxInt(u32),
        value: Span = .empty,
    };

    pub const Variant = extern struct {
        section: u32 = std.math.maxInt(u32),
        version: u32 = 0,
        pool: u32 = std.math.maxInt(u32),
        name: Span = .empty,
        data: Span = .empty,
        classed: Span = .empty,
        icon_edit: u32 = std.math.maxInt(u32),
        attributes_first: u32 = 0,
        attributes_count: u32 = 0,
    };

    pub const IconEdit = extern struct {
        version: Span = .empty,
        class_name_parts_first: u32 = 0,
        class_name_parts_count: u32 = 0,
        class_major: u16 = 0,
        class_minor: u16 = 0,
        class_fix: u16 = 0,
        class_build: u16 = 0,
        data_unknown_0: u16 = 0,
        data_unknown_2: u16 = 0,
        path_type: u32 = 0,
        path_components_first: u32 = 0,
        path_components_count: u32 = 0,
        composite: Span = .empty,
        layers_first: u32 = 0,
        layers_count: u32 = 0,
        texts_first: u32 = 0,
        texts_count: u32 = 0,
        words_first: u32 = 0,
        words_count: u32 = 0,
        font: Span = .empty,
        end_bytes_first: u32 = 0,
        end_bytes_count: u32 = 0,
    };

    pub const IconLayer = extern struct {
        class_name_parts_first: u32 = 0,
        class_name_parts_count: u32 = 0,
        class_major: u16 = 0,
        class_minor: u16 = 0,
        class_fix: u16 = 0,
        class_build: u16 = 0,
        unknown_0: i32 = 0,
        unknown_4: i32 = 0,
        name: Span = .empty,
        end_unknown_0: u8 = 0,
        end_unknown_1: u8 = 0,
        end_unknown_2: u16 = 0,
        picture_form: u32 = 0,
        rect_top: i16 = 0,
        rect_left: i16 = 0,
        rect_bottom: i16 = 0,
        rect_right: i16 = 0,
        depth: u16 = 0,
        picture_unknown_28: u16 = 0,
        picture_unknown_20: u32 = 0,
        picture_unknown_24: u32 = 0,
        pixels: Span = .empty,
        mask: Span = .empty,
        picture: Span = .empty,
    };

    pub const Print = extern struct {
        section: u32 = std.math.maxInt(u32),
        zero_0: u32 = 0,
        unknown_4: u32 = 0,
        zero_16: u32 = 0,
        zero_24: u32 = 0,
        pixels_per_point: u32 = 0,
        margin_top: u32 = 0,
        margin_left: u32 = 0,
        margin_bottom: u32 = 0,
        margin_right: u32 = 0,
        unknown_116: u32 = 0,
        printable_height_pixels: u16 = 0,
        printable_width_pixels: u16 = 0,
        printable_height_points: u16 = 0,
        printable_width_points: u16 = 0,
        printable_height_points_again: u16 = 0,
        printable_width_points_again: u16 = 0,
        unknown_8: u32 = 0,
        unknown_12: u32 = 0,
        unknown_36: u32 = 0,
        unknown_40: u32 = 0,
        unknown_44: u32 = 0,
        unknown_76: u32 = 0,
        unknown_80: u32 = 0,
        unknown_84: u32 = 0,
        unknown_88: u32 = 0,
        unknown_108: u32 = 0,
        extra_words_first: u32 = 0,
        extra_words_count: u32 = 0,
    };

    pub const Metafile = extern struct {
        section: u32 = std.math.maxInt(u32),
        bounds_left: i32 = 0,
        bounds_top: i32 = 0,
        bounds_right: i32 = 0,
        bounds_bottom: i32 = 0,
        frame_left: i32 = 0,
        frame_top: i32 = 0,
        frame_right: i32 = 0,
        frame_bottom: i32 = 0,
        version: u32 = 0,
        file_bytes: u32 = 0,
        header_record_count: u32 = 0,
        handle_count: u16 = 0,
        reserved: u16 = 0,
        description_length: u32 = 0,
        description_offset: u32 = 0,
        palette_entries: u32 = 0,
        device_width: u32 = 0,
        device_height: u32 = 0,
        device_width_mm: u32 = 0,
        device_height_mm: u32 = 0,
        header_rest: Span = .empty,
        records_first: u32 = 0,
        records_count: u32 = 0,
        rest: Span = .empty,
    };

    pub const MetafileRecord = extern struct {
        type: u32 = 0,
        rest: Span = .empty,
        words_first: u32 = 0,
        words_count: u32 = 0,
        bitmap_info: Span = .empty,
        bits: Span = .empty,
        windows_metafile: Span = .empty,
    };

    pub const TextRecord = extern struct {
        section: u32 = std.math.maxInt(u32),
        unknown_8: u32 = 0,
        background: u32 = 0,
        zero_36: u32 = 0,
        rect_top: i16 = 0,
        rect_left: i16 = 0,
        rect_bottom: i16 = 0,
        rect_right: i16 = 0,
        unknown_0: u32 = 0,
        unknown_4: u32 = 0,
        unknown_20: u32 = 0,
        unknown_24: u32 = 0,
        unknown_28: u32 = 0,
        unknown_32: u32 = 0,
        unknown_44: u32 = 0,
        unknown_48: u32 = 0,
        unknown_52: u32 = 0,
        unknown_56: u32 = 0,
        unknown_60: u32 = 0,
        unknown_64: u32 = 0,
        unknown_68: u32 = 0,
        runs_first: u32 = 0,
        runs_count: u32 = 0,
    };

    pub const CHeap = extern struct {
        section: u32 = std.math.maxInt(u32),
        records_first: u32 = 0,
        records_count: u32 = 0,
        rest: Span = .empty,
        values_first: u32 = 0,
        values_count: u32 = 0,
    };

    pub const Directory = extern struct {
        section: u32 = std.math.maxInt(u32),
        unknown_0: u32 = 0,
        version: u32 = 0,
        unknown_12: u32 = 0,
        unknown_16: u32 = 0,
        entries_first: u32 = 0,
        entries_count: u32 = 0,
    };

    pub const DirectoryEntry = extern struct {
        id: u32 = 0,
        kind: u32 = 0,
        version: u32 = 0,
        unknown_12: u32 = 0,
        unknown_16: u32 = 0,
        unknown_20: u32 = 0,
        unknown_24: u32 = 0,
        unknown_28: u32 = 0,
        name: Span = .empty,
    };

    pub const Fault = extern struct {
        section: u32 = std.math.maxInt(u32),
        at: u32 = 0,
        reason: u32 = 0,
    };

    pub const Object = extern struct {
        oid: u32 = 0,
        record: u32 = std.math.maxInt(u32),
        parent: u32 = std.math.maxInt(u32),
        end: u32 = 0,
        class_code: u16 = 0,
        heap: u8 = 0,
        role: u8 = 0,
        flags: u32 = 0,
        bounds: [4]i32 = @splat(0),
        has_bounds: u16 = 0,
        carries: u8 = 0,
        carries_basis: u8 = 0,
        depth: u32 = 0,
        label: Span = .empty,
        type: u32 = std.math.maxInt(u32),
        colors: [4]u32 = @splat(0),
    };

    pub const Reference = extern struct {
        owner: u32 = std.math.maxInt(u32),
        record: u32 = std.math.maxInt(u32),
        target_oid: u32 = 0,
        target: u32 = std.math.maxInt(u32),
        record_id: u32 = 0,
    };

    pub const Extent = extern struct {
        table: u16 = 0,
        field_index: u16 = std.math.maxInt(u16),
        row: u32 = 0,
        at: u32 = 0,
        len: u32 = 0,
    };

    pub const Node = extern struct {
        object: u32 = std.math.maxInt(u32),
        kind: u32 = 0,
        what: u32 = std.math.maxInt(u32),
        variant: u32 = 0,
        border: u32 = 0,
        frame: u32 = std.math.maxInt(u32),
        inside: u32 = std.math.maxInt(u32),
        terminals_first: u32 = 0,
        terminals_count: u32 = 0,
        text: Span = .empty,
        path: Span = .empty,
        path_base: u32 = 0,
        path_components_first: u32 = 0,
        path_components_count: u32 = 0,
        diagram: u32 = std.math.maxInt(u32),
    };

    pub const Terminal = extern struct {
        object: u32 = std.math.maxInt(u32),
        node: u32 = std.math.maxInt(u32),
        index: u32 = 0,
        wire: u32 = std.math.maxInt(u32),
        stands_for: u32 = std.math.maxInt(u32),
        type: u32 = std.math.maxInt(u32),
        direction: u8 = 0,
        role: u8 = 0,
        flags: u8 = 0,
        reserved: u8 = 0,
        pair: u32 = std.math.maxInt(u32),
        frame: u32 = std.math.maxInt(u32),
        border: u32 = std.math.maxInt(u32),
        part_flags: u32 = 0,
        glyph: u32 = std.math.maxInt(u32),
        name: Span = .empty,
        attach: [2]i32 = @splat(0),
        rect: [4]i32 = @splat(0),
    };

    pub const Wire = extern struct {
        object: u32 = std.math.maxInt(u32),
        type_code: u8 = 0,
        dimensions: u8 = 0,
        route_fidelity: u8 = 0,
        flags: u8 = 0,
        type_depth: u8 = 0,
        reserved_1: u8 = 0,
        reserved_2: u16 = 0,
        type: u32 = std.math.maxInt(u32),
        frame: u32 = std.math.maxInt(u32),
        inside: u32 = std.math.maxInt(u32),
        net: u32 = 0,
        net_type: u32 = std.math.maxInt(u32),
        net_carries: u8 = 0,
        reserved_3: u8 = 0,
        reserved_4: u16 = 0,
        net_flags: u32 = 0,
        source: u32 = std.math.maxInt(u32),
        ends_first: u32 = 0,
        ends_count: u32 = 0,
        segments_first: u32 = 0,
        segments_count: u32 = 0,
    };

    pub const WireEnd = extern struct {
        wire: u32 = std.math.maxInt(u32),
        terminal: u32 = std.math.maxInt(u32),
        object: u32 = std.math.maxInt(u32),
        object_oid: u32 = 0,
        type: u32 = std.math.maxInt(u32),
        flags: u32 = 0,
        anchor: [4]i32 = @splat(0),
        meets: [4]i32 = @splat(0),
        segment: u32 = std.math.maxInt(u32),
        segment_point: u32 = 0,
        placement: u32 = 0,
        heading: [2]i32 = @splat(0),
    };

    pub const WireSegment = extern struct {
        from: [2]i32 = @splat(0),
        to: [2]i32 = @splat(0),
        from_junction: u16 = 0,
        to_junction: u16 = 0,
    };

    pub const Structure = extern struct {
        object: u32 = std.math.maxInt(u32),
        kind: u32 = 0,
        frames_first: u32 = 0,
        frames_count: u32 = 0,
        shown: u32 = std.math.maxInt(u32),
        default_frame: u32 = std.math.maxInt(u32),
        label: Span = .empty,
    };

    pub const Frame = extern struct {
        object: u32 = std.math.maxInt(u32),
        structure: u32 = std.math.maxInt(u32),
        index: u32 = 0,
        ranges_first: u32 = 0,
        ranges_count: u32 = 0,
        flags: u32 = 0,
    };

    pub const CaseRange = extern struct {
        low: i32 = 0,
        high: i32 = 0,
        low_bound: u8 = 0,
        high_bound: u8 = 0,
        text_form: u16 = 0,
        text: Span = .empty,
        high_text: Span = .empty,
        order: u32 = 0,
    };

    pub const Constant = extern struct {
        object: u32 = std.math.maxInt(u32),
        type: u32 = std.math.maxInt(u32),
        kind: u8 = 0,
        reserved_1: u8 = 0,
        reserved_2: u16 = 0,
        first_shown: u32 = 0,
        integer: i64 = 0,
        number: f64 = 0,
        text: Span = .empty,
        raw: Span = .empty,
        label: Span = .empty,
        format: Span = .empty,
        elements_first: u32 = 0,
        elements_count: u32 = 0,
        dimensions_first: u32 = 0,
        dimensions_count: u32 = 0,
        path_components_first: u32 = 0,
        path_components_count: u32 = 0,
        path_base: u32 = 0,
        reserved_3: u32 = 0,
        fraction: u64 = 0,
    };

    pub const Control = extern struct {
        object: u32 = std.math.maxInt(u32),
        display: u32 = std.math.maxInt(u32),
        type: u32 = std.math.maxInt(u32),
        pane_index: u32 = std.math.maxInt(u32),
        indicator: bool = false,
        flags: u8 = 0,
        reserved: u16 = 0,
        items_first: u32 = 0,
        items_count: u32 = 0,
        terminal_node: u32 = std.math.maxInt(u32),
        minimum: f64 = 0,
        maximum: f64 = 0,
        label_row: u32 = std.math.maxInt(u32),
        default_value: u32 = std.math.maxInt(u32),
    };

    pub const Draw = extern struct {
        object: u32 = std.math.maxInt(u32),
        flags: u32 = 0,
        part: u32 = 0,
        rect: [4]i32 = @splat(0),
        wire: u32 = std.math.maxInt(u32),
        glyph: u32 = std.math.maxInt(u32),
        target: u32 = std.math.maxInt(u32),
        target_rect: [4]i32 = @splat(0),
    };

    pub const LinkName = extern struct {
        texts_first: u32 = 0,
        texts_count: u32 = 0,
    };

    pub const LinkPath = extern struct {
        link: u32 = std.math.maxInt(u32),
        link_part: u32 = std.math.maxInt(u32),
        path_base: u32 = 0,
        components_first: u32 = 0,
        components_count: u32 = 0,
        in_vi_lib: u32 = 0,
    };

    pub const TypeView = extern struct {
        resolved: u32 = std.math.maxInt(u32),
        element: u32 = std.math.maxInt(u32),
        members_first: u32 = 0,
        members_count: u32 = 0,
        flags: u32 = 0,
        pool: u32 = std.math.maxInt(u32),
    };

    pub const TypeMember = extern struct {
        type: u32 = std.math.maxInt(u32),
        flags: u32 = 0,
    };

    pub const Summary = extern struct {
        name: Span = .empty,
        title: Span = .empty,
        version_row: u32 = std.math.maxInt(u32),
        libraries_first: u32 = 0,
        libraries_count: u32 = 0,
        diagram: u32 = std.math.maxInt(u32),
        panel: u32 = std.math.maxInt(u32),
        text_encoding: u32 = 0,
        text_encoding_basis: u32 = 0,
        connector: u32 = std.math.maxInt(u32),
    };

    pub const Utf8Text = extern struct {
        source: Span = .empty,
        utf8: Span = .empty,
    };

    pub const Coverage = extern struct {
        section: u32 = std.math.maxInt(u32),
        inflated_len: u32 = 0,
        undecoded: u32 = 0,
        stored_at: u32 = 0,
        stored_len: u32 = 0,
    };

    pub const ObjectText = extern struct {
        object: u32 = std.math.maxInt(u32),
        kind: u32 = 0,
        text: Span = .empty,
    };

    pub const Label = extern struct {
        object: u32 = std.math.maxInt(u32),
        owner: u32 = std.math.maxInt(u32),
        flags: u32 = 0,
        font: u32 = std.math.maxInt(u32),
        runs_first: u32 = 0,
        runs_count: u32 = 0,
        part_role: u32 = std.math.maxInt(u32),
    };

    pub const TextRun = extern struct {
        start: u32 = 0,
        font: u32 = std.math.maxInt(u32),
        color: u32 = std.math.maxInt(u32),
    };

    pub const Tag = extern struct {
        tag: u32 = 0,
        body_table: u16 = 0,
        reserved: u16 = 0,
        name: Span = .empty,
        doc: Span = .empty,
    };

    pub const Class = extern struct {
        code: u16 = 0,
        heap: u8 = 0,
        role: u8 = 0,
        standing: u16 = 0,
        reserved: u16 = 0,
        name: Span = .empty,
        key: Span = .empty,
    };

    pub const Attribute = extern struct {
        id: u16 = 0,
        id_space: u16 = 0,
        value_kind: u16 = 0,
        standing: u16 = 0,
        name: Span = .empty,
    };

    pub const TypeCode = extern struct {
        code: u8 = 0,
        width: u8 = 0,
        numeric_kind: u8 = 0,
        family: u8 = 0,
        name: Span = .empty,
    };

    pub const NamedCode = extern struct {
        code: u32 = 0,
        name: Span = .empty,
    };

    pub const Primitive = extern struct {
        id: u32 = 0,
        name: Span = .empty,
        name_basis: u32 = 0,
    };

    pub const PrimitiveTerminal = extern struct {
        id: u32 = 0,
        terminal_index: u16 = 0,
        by_class: u16 = 0,
        size: [2]i16 = @splat(0),
        offset: [2]i16 = @splat(0),
    };

    pub const RuleInfo = extern struct {
        rule: u16 = 0,
        table: u16 = std.math.maxInt(u16),
        reserved: u32 = 0,
        name: Span = .empty,
        doc: Span = .empty,
    };

    pub const EnumValue = extern struct {
        type: Span = .empty,
        name: Span = .empty,
        doc: Span = .empty,
        value: u32 = 0,
        is_flag: u32 = 0,
    };

    pub fn Row(comptime t: Table) type {
        return switch (t) {
            .file => plain.File,
            .section => plain.Section,
            .@"opaque" => plain.Opaque,
            .deviation => plain.Deviation,
            .word => plain.Word,
            .text => plain.Text,
            .heap => plain.Heap,
            .record => plain.Record,
            .item => plain.Item,
            .type_pool => plain.TypePool,
            .type => plain.Type,
            .type_map => plain.TypeMap,
            .type_map_entry => plain.TypeMapEntry,
            .heap_type_list => plain.HeapTypeList,
            .data_space => plain.DataSpace,
            .data_slot => plain.DataSlot,
            .link_list => plain.LinkList,
            .link => plain.Link,
            .link_part => plain.LinkPart,
            .text_block => plain.TextBlock,
            .number_block => plain.NumberBlock,
            .number_record => plain.NumberRecord,
            .digest => plain.Digest,
            .version => plain.Version,
            .save_record => plain.SaveRecord,
            .history => plain.History,
            .font_table => plain.FontTable,
            .font => plain.Font,
            .type_ref => plain.TypeRef,
            .icon => plain.Icon,
            .image => plain.Image,
            .picture => plain.Picture,
            .picture_chunk => plain.PictureChunk,
            .code => plain.Code,
            .code_region => plain.CodeRegion,
            .code_import => plain.CodeImport,
            .code_fixup => plain.CodeFixup,
            .tag_store => plain.TagStore,
            .tag_entry => plain.TagEntry,
            .variant => plain.Variant,
            .icon_edit => plain.IconEdit,
            .icon_layer => plain.IconLayer,
            .print => plain.Print,
            .metafile => plain.Metafile,
            .metafile_record => plain.MetafileRecord,
            .text_record => plain.TextRecord,
            .c_heap => plain.CHeap,
            .directory => plain.Directory,
            .directory_entry => plain.DirectoryEntry,
            .fault => plain.Fault,
            .object => plain.Object,
            .reference => plain.Reference,
            .extent => plain.Extent,
            .node => plain.Node,
            .terminal => plain.Terminal,
            .wire => plain.Wire,
            .wire_end => plain.WireEnd,
            .wire_segment => plain.WireSegment,
            .structure => plain.Structure,
            .frame => plain.Frame,
            .case_range => plain.CaseRange,
            .constant => plain.Constant,
            .control => plain.Control,
            .draw => plain.Draw,
            .derived_word => plain.Word,
            .derived_text => plain.Text,
            .link_name => plain.LinkName,
            .link_path => plain.LinkPath,
            .type_view => plain.TypeView,
            .type_member => plain.TypeMember,
            .summary => plain.Summary,
            .utf8_text => plain.Utf8Text,
            .coverage => plain.Coverage,
            .object_text => plain.ObjectText,
            .label => plain.Label,
            .text_run => plain.TextRun,
            .tag => plain.Tag,
            .class => plain.Class,
            .attribute => plain.Attribute,
            .type_code => plain.TypeCode,
            .refnum_kind => plain.NamedCode,
            .measure_flavor => plain.NamedCode,
            .primitive => plain.Primitive,
            .primitive_terminal => plain.PrimitiveTerminal,
            .rule_info => plain.RuleInfo,
            .enum_value => plain.EnumValue,
        };
    }
};

pub fn Ref(comptime t: Table) type {
    return switch (t) {
        .file => FileRow,
        .section => SectionRow,
        .@"opaque" => OpaqueRow,
        .deviation => DeviationRow,
        .word => WordRow,
        .text => TextRow,
        .heap => HeapRow,
        .record => RecordRow,
        .item => ItemRow,
        .type_pool => TypePoolRow,
        .type => TypeRow,
        .type_map => TypeMapRow,
        .type_map_entry => TypeMapEntryRow,
        .heap_type_list => HeapTypeListRow,
        .data_space => DataSpaceRow,
        .data_slot => DataSlotRow,
        .link_list => LinkListRow,
        .link => LinkRow,
        .link_part => LinkPartRow,
        .text_block => TextBlockRow,
        .number_block => NumberBlockRow,
        .number_record => NumberRecordRow,
        .digest => DigestRow,
        .version => VersionRow,
        .save_record => SaveRecordRow,
        .history => HistoryRow,
        .font_table => FontTableRow,
        .font => FontRow,
        .type_ref => TypeRefRow,
        .icon => IconRow,
        .image => ImageRow,
        .picture => PictureRow,
        .picture_chunk => PictureChunkRow,
        .code => CodeRow,
        .code_region => CodeRegionRow,
        .code_import => CodeImportRow,
        .code_fixup => CodeFixupRow,
        .tag_store => TagStoreRow,
        .tag_entry => TagEntryRow,
        .variant => VariantRow,
        .icon_edit => IconEditRow,
        .icon_layer => IconLayerRow,
        .print => PrintRow,
        .metafile => MetafileRow,
        .metafile_record => MetafileRecordRow,
        .text_record => TextRecordRow,
        .c_heap => CHeapRow,
        .directory => DirectoryRow,
        .directory_entry => DirectoryEntryRow,
        .fault => FaultRow,
        .object => ObjectRow,
        .reference => ReferenceRow,
        .extent => ExtentRow,
        .node => NodeRow,
        .terminal => TerminalRow,
        .wire => WireRow,
        .wire_end => WireEndRow,
        .wire_segment => WireSegmentRow,
        .structure => StructureRow,
        .frame => FrameRow,
        .case_range => CaseRangeRow,
        .constant => ConstantRow,
        .control => ControlRow,
        .draw => DrawRow,
        .derived_word => DerivedWordRow,
        .derived_text => DerivedTextRow,
        .link_name => LinkNameRow,
        .link_path => LinkPathRow,
        .type_view => TypeViewRow,
        .type_member => TypeMemberRow,
        .summary => SummaryRow,
        .utf8_text => Utf8TextRow,
        .coverage => CoverageRow,
        .object_text => ObjectTextRow,
        .label => LabelRow,
        .text_run => TextRunRow,
        .tag => TagRow,
        .class => ClassRow,
        .attribute => AttributeRow,
        .type_code => TypeCodeRow,
        .refnum_kind => RefnumKindRow,
        .measure_flavor => MeasureFlavorRow,
        .primitive => PrimitiveRow,
        .primitive_terminal => PrimitiveTerminalRow,
        .rule_info => RuleInfoRow,
        .enum_value => EnumValueRow,
    };
}

pub fn Enum(comptime c_name: []const u8) type {
    if (comptime std.mem.eql(u8, c_name, "lw_status")) return Status;
    if (comptime std.mem.eql(u8, c_name, "lw_emit_form")) return EmitForm;
    if (comptime std.mem.eql(u8, c_name, "lw_rule")) return Rule;
    if (comptime std.mem.eql(u8, c_name, "lw_layer")) return Layer;
    if (comptime std.mem.eql(u8, c_name, "lw_field_type")) return FieldType;
    if (comptime std.mem.eql(u8, c_name, "lw_field_flags")) return FieldFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_text_encoding")) return TextEncoding;
    if (comptime std.mem.eql(u8, c_name, "lw_text_encoding_basis")) return TextEncodingBasis;
    if (comptime std.mem.eql(u8, c_name, "lw_carries_basis")) return CarriesBasis;
    if (comptime std.mem.eql(u8, c_name, "lw_class_role")) return ClassRole;
    if (comptime std.mem.eql(u8, c_name, "lw_heap_kind")) return HeapKind;
    if (comptime std.mem.eql(u8, c_name, "lw_object_flags")) return ObjectFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_control_flags")) return ControlFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_node_kind")) return NodeKind;
    if (comptime std.mem.eql(u8, c_name, "lw_border_kind")) return BorderKind;
    if (comptime std.mem.eql(u8, c_name, "lw_path_base")) return PathBase;
    if (comptime std.mem.eql(u8, c_name, "lw_direction")) return Direction;
    if (comptime std.mem.eql(u8, c_name, "lw_terminal_role")) return TerminalRole;
    if (comptime std.mem.eql(u8, c_name, "lw_terminal_flags")) return TerminalFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_net_flags")) return NetFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_wire_flags")) return WireFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_route_fidelity")) return RouteFidelity;
    if (comptime std.mem.eql(u8, c_name, "lw_end_placement")) return EndPlacement;
    if (comptime std.mem.eql(u8, c_name, "lw_wire_end_flags")) return WireEndFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_junction")) return Junction;
    if (comptime std.mem.eql(u8, c_name, "lw_constant_kind")) return ConstantKind;
    if (comptime std.mem.eql(u8, c_name, "lw_type_view_flags")) return TypeViewFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_parameter_flags")) return ParameterFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_draw_flags")) return DrawFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_draw_part")) return DrawPart;
    if (comptime std.mem.eql(u8, c_name, "lw_label_flags")) return LabelFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_object_text_kind")) return ObjectTextKind;
    if (comptime std.mem.eql(u8, c_name, "lw_structure_kind")) return StructureKind;
    if (comptime std.mem.eql(u8, c_name, "lw_frame_flags")) return FrameFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_case_text_form")) return CaseTextForm;
    if (comptime std.mem.eql(u8, c_name, "lw_bound")) return Bound;
    if (comptime std.mem.eql(u8, c_name, "lw_fault_reason")) return FaultReason;
    if (comptime std.mem.eql(u8, c_name, "lw_wrapper")) return Wrapper;
    if (comptime std.mem.eql(u8, c_name, "lw_record_shape")) return RecordShape;
    if (comptime std.mem.eql(u8, c_name, "lw_record_flags")) return RecordFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_item_kind")) return ItemKind;
    if (comptime std.mem.eql(u8, c_name, "lw_type_grammar")) return TypeGrammar;
    if (comptime std.mem.eql(u8, c_name, "lw_type_shape")) return TypeShape;
    if (comptime std.mem.eql(u8, c_name, "lw_type_map_form")) return TypeMapForm;
    if (comptime std.mem.eql(u8, c_name, "lw_type_map_flags")) return TypeMapFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_heap_type_list_form")) return HeapTypeListForm;
    if (comptime std.mem.eql(u8, c_name, "lw_link_part_kind")) return LinkPartKind;
    if (comptime std.mem.eql(u8, c_name, "lw_link_slot")) return LinkSlot;
    if (comptime std.mem.eql(u8, c_name, "lw_text_form")) return TextForm;
    if (comptime std.mem.eql(u8, c_name, "lw_number_form")) return NumberForm;
    if (comptime std.mem.eql(u8, c_name, "lw_number_scope")) return NumberScope;
    if (comptime std.mem.eql(u8, c_name, "lw_digest_form")) return DigestForm;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_status_flags")) return ViStatusFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_option_flags")) return ViOptionFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_window_flags")) return ViWindowFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_hidden_button_flags")) return ViHiddenButtonFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_panel_flags")) return ViPanelFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_state_flags")) return ViStateFlags;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_priority")) return ViPriority;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_kind")) return ViKind;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_execution_system")) return ViExecutionSystem;
    if (comptime std.mem.eql(u8, c_name, "lw_vi_control_style")) return ViControlStyle;
    if (comptime std.mem.eql(u8, c_name, "lw_save_tail_form")) return SaveTailForm;
    if (comptime std.mem.eql(u8, c_name, "lw_type_ref_form")) return TypeRefForm;
    if (comptime std.mem.eql(u8, c_name, "lw_image_form")) return ImageForm;
    if (comptime std.mem.eql(u8, c_name, "lw_picture_form")) return PictureForm;
    if (comptime std.mem.eql(u8, c_name, "lw_code_form")) return CodeForm;
    if (comptime std.mem.eql(u8, c_name, "lw_tag_store_form")) return TagStoreForm;
    if (comptime std.mem.eql(u8, c_name, "lw_tag_value_framing")) return TagValueFraming;
    if (comptime std.mem.eql(u8, c_name, "lw_icon_picture_form")) return IconPictureForm;
    if (comptime std.mem.eql(u8, c_name, "lw_standing")) return Standing;
    if (comptime std.mem.eql(u8, c_name, "lw_id_space")) return IdSpace;
    if (comptime std.mem.eql(u8, c_name, "lw_value_kind")) return ValueKind;
    if (comptime std.mem.eql(u8, c_name, "lw_type_family")) return TypeFamily;
    if (comptime std.mem.eql(u8, c_name, "lw_numeric_kind")) return NumericKind;
    if (comptime std.mem.eql(u8, c_name, "lw_name_basis")) return NameBasis;
    @compileError(c_name ++ " is not an enumeration of the header");
}

const std = @import("std");
