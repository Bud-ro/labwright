/// The tables of a parsed document: the single description `gen_doc_tables.dart` renders into
/// `lib/src/generated/doc_tables.dart` and `native/labwright_rsrc.h`, and the one a native
/// parser fills. Every table is a set of equally long fixed-width columns; text and byte runs
/// live in arenas and are named by an offset column and a length column; an optional value is
/// a bit of the table's `present` column; a cross-reference is a row index.
library;

enum Scalar {
  u8('Uint8List', 'uint8_t'),
  u16('Uint16List', 'uint16_t'),
  i16('Int16List', 'int16_t'),
  u32('Uint32List', 'uint32_t'),
  i32('Int32List', 'int32_t'),
  f64('Float64List', 'double');

  const Scalar(this.dartList, this.cType);

  final String dartList;

  final String cType;
}

/// How a schema column expands into table columns.
enum Shape {
  /// One column.
  scalar([''], ['']),

  /// Four edges.
  rect(['Top', 'Left', 'Bottom', 'Right'], [' top edge', ' left edge', ' bottom edge', ' right edge']),

  /// A run of rows of another table.
  range(['First', 'Count'], [': the first row', ': the number of rows']),

  /// A run of bytes in an arena.
  span(['At', 'Len'], [': the offset of the first byte', ': the number of bytes']);

  const Shape(this.suffixes, this.docSuffixes);

  final List<String> suffixes;

  final List<String> docSuffixes;
}

class Col {
  const Col(this.name, this.type, this.doc) : shape = Shape.scalar;

  const Col.rect(this.name, this.type, this.doc) : shape = Shape.rect;

  const Col.range(this.name, this.doc) : shape = Shape.range, type = Scalar.u32;

  const Col.span(this.name, this.doc) : shape = Shape.span, type = Scalar.u32;

  final String name;

  final Scalar type;

  final String doc;

  final Shape shape;
}

/// A set of named values a `u8` column holds, or of bits a `present` column holds.
class Enumeration {
  const Enumeration(this.name, this.doc, this.values, {this.bits = false});

  final String name;

  final String doc;

  /// Each value's name and doc string, in value order.
  final List<(String, String)> values;

  /// Whether each value is one bit, `1 << index`, rather than the index itself.
  final bool bits;
}

class Tab {
  const Tab(this.name, this.doc, this.columns, {this.present});

  final String name;

  final String doc;

  final List<Col> columns;

  /// The optional fields of a row, one bit each in its `present` column.
  final List<(String, String)>? present;
}

class Arena {
  const Arena(this.name, this.doc);

  final String name;

  final String doc;
}

const arenas = [
  Arena('inflated', 'The inflated payloads of the compressed sections, back to back.'),
  Arena('strings', 'The text the parser derives from records, one byte per character.'),
];

const enumerations = [
  Enumeration('SectionSpace', 'Which block list a section belongs to.', [
    ('own', "The file's own sections."),
    ('embedded', 'Sections of embedded resources (`LIBN`, `VINS`).'),
  ]),
  Enumeration('HeapKind', 'Which heap a section holds.', [
    ('blockDiagram', 'A `BDHb` section.'),
    ('frontPanel', 'An `FPHb` section.'),
  ]),
  Enumeration('TypeEvidence', "What an object's records say about the kind of its data.", [
    ('clnNode', 'A `symbolName` record: a Call Library node.'),
    ('path', 'A `path` record.'),
    ('enumRing', 'A `stringTable` record: an enum or ring.'),
    ('numeric', 'A `formatString` record: a number.'),
    ('integerFormat', "The format string's conversion character is `b`, `d`, `o`, `x` or `X`."),
  ], bits: true),
];

const tables = [
  Tab('container', 'The file header and VI name; one row, none for a document built from loose sections.', [
    Col('formatVersion', Scalar.u16, 'The `u16` at 6.'),
    Col('fileType', Scalar.u32, 'The 4CC at 8, big-endian.'),
    Col('creator', Scalar.u32, 'The 4CC at 12, big-endian.'),
    Col('infoOffset', Scalar.u32, 'Start of the info area within the file.'),
    Col('infoSize', Scalar.u32, 'The `u32` at 20.'),
    Col('dataOffset', Scalar.u32, 'Start of the data area within the file.'),
    Col('dataSize', Scalar.u32, 'The `u32` at 28.'),
    Col.span('name', 'The VI name within the file; empty when the info area carries none.'),
    Col('ownSections', Scalar.u32, 'How many rows of `section`, from the first, are the own namespace.'),
  ]),
  Tab('block', 'One row per block-list entry present in the file, the entry past the stored count included.', [
    Col('tag', Scalar.u32, 'The 4CC, big-endian.'),
    Col('sectionCountMinus1', Scalar.u32, 'The stored count word: one less than the sections.'),
    Col('descRel', Scalar.u32, "Offset of the block's descriptors, counted from the block list plus 8."),
  ]),
  Tab('section', 'Every section whose payload lies in the file: the own namespace in block order, then the embedded.', [
    Col('tag', Scalar.u32, 'The 4CC of the block, big-endian.'),
    Col('index', Scalar.u32, "Position among the block's sections."),
    Col('space', Scalar.u8, 'A `SectionSpace`.'),
    Col('secRel', Scalar.u32, "Offset of the section's length word within the data area."),
    Col.span('stored', 'The payload as stored, after its length word, within the file.'),
    Col.span('body', 'The payload inflated: within `inflated` when `compressed`, else the stored span.'),
    Col('compressed', Scalar.u8, 'Whether the stored payload is a verified compressed envelope.'),
  ]),
  Tab('heap', 'One row per `BDHb` or `FPHb` section of at least six bytes, block diagrams first.', [
    Col('section', Scalar.u32, 'The row of `section` the heap was read from.'),
    Col('kind', Scalar.u8, 'A `HeapKind`.'),
    Col.range('objects', "The heap's rows of `object`"),
  ]),
  Tab(
    'object',
    'One row per heap object, every heap in `heap` order and each heap in record order. Offsets are '
        "within the heap's body.",
    [
      Col('oid', Scalar.u32, 'The object id the header declares.'),
      Col('classCode', Scalar.u16, 'The class code the header declares.'),
      Col('parent', Scalar.i32, 'The row of the enclosing object, -1 for a root.'),
      Col('offset', Scalar.u32, 'Offset of the object header.'),
      Col('end', Scalar.u32, "Where the object's records end."),
      Col('present', Scalar.u32, 'The `ObjectField` bits of the optional fields the row carries.'),
      Col('typeEvidence', Scalar.u8, '`TypeEvidence` bits.'),
      Col('termCount', Scalar.u32, 'The number of size records.'),
      Col.rect('bounds', Scalar.i16, "The bounds record, relative to the parent's origin:"),
      Col.rect('absBounds', Scalar.i32, "The bounds shifted by every ancestor's origin:"),
      Col('boundsOffset', Scalar.u32, "Offset of the bounds record's payload."),
      Col('labelOffset', Scalar.u32, 'Offset of the caption record, header included.'),
      Col('labelLength', Scalar.u32, 'Byte length of the caption record.'),
      Col.span('label', 'The caption, else the `shortText` attribute, within `strings`'),
      Col.span('helpText', 'The description record, within `strings`'),
      Col.span('displayFormat', 'The `formatStyle` attribute, within `strings`'),
      Col('objFlags', Scalar.u32, 'The `objFlags` attribute.'),
      Col('typeDescIdx', Scalar.u32, 'The `typeDescIndex` attribute.'),
      Col('bgRgb', Scalar.u32, 'The `backgroundColor` attribute as `0xRRGGBB`.'),
      Col('fgRgb', Scalar.u32, 'The `fgColor` attribute as `0xRRGGBB`.'),
      Col('contentRgb', Scalar.u32, 'The `contentColor` attribute as `0xRRGGBB`.'),
      Col('labelModeWord', Scalar.u32, 'The `cosmColorB` word of a label.'),
      Col('arrayIndex', Scalar.u32, 'The displayed element index of an array container.'),
      Col.range('refs', "The object's rows of `ref`"),
      Col.range('textRuns', "The object's rows of `text_run`"),
      Col.range('items', "The object's rows of `item`"),
      Col.rect('termBounds', Scalar.i16, 'The `termBounds` attribute of a block-diagram object:'),
      Col('termBmp', Scalar.u32, 'The `termBMPs` attribute of a block-diagram object.'),
      Col('chromeRgb', Scalar.u32, 'The `structColor` (block diagram) or `borderColor` (front panel) attribute.'),
      Col('conNum', Scalar.u32, 'The `conNum` attribute of a front-panel data object.'),
      Col('payload', Scalar.i32, "The row of the table the object's class selects, -1 for a class with none."),
    ],
    present: [
      ('bounds', '`bounds`.'),
      ('boundsRecord', '`boundsOffset`.'),
      ('absBounds', '`absBounds`.'),
      ('labelRecord', 'A caption record: `labelOffset` and `labelLength`.'),
      ('label', '`label`.'),
      ('helpText', '`helpText`.'),
      ('displayFormat', '`displayFormat`.'),
      ('objFlags', '`objFlags`.'),
      ('typeDescIdx', '`typeDescIdx`.'),
      ('bgRgb', '`bgRgb`.'),
      ('fgRgb', '`fgRgb`.'),
      ('contentRgb', '`contentRgb`.'),
      ('labelModeWord', '`labelModeWord`.'),
      ('arrayIndex', '`arrayIndex`.'),
      ('termBounds', '`termBounds`.'),
      ('termBmp', '`termBmp`.'),
      ('chromeRgb', '`chromeRgb`.'),
      ('conNum', '`conNum`.'),
    ],
  ),
  Tab('ref', "Every reference record, grouped by owner in owner order, each owner's in record order.", [
    Col('owner', Scalar.u32, 'The row of `object` that carries the reference.'),
    Col('kind', Scalar.u16, 'The reference id, `(lead & 3) << 8 | id`.'),
    Col('target', Scalar.u32, 'The oid the reference names.'),
  ]),
  Tab('text_run', "The font runs of objects' text.", [
    Col('start', Scalar.u32, 'The character index the run starts at.'),
    Col('fontId', Scalar.u32, 'The `FTAB` font id.'),
  ]),
  Tab('item', 'Enum and ring item names, from string table records.', [Col.span('text', 'The name, within `strings`')]),
  Tab('selector_range', "The entries of case structures' selector range lists.", [
    Col('low', Scalar.i32, 'The low end.'),
    Col('high', Scalar.i32, 'The high end.'),
    Col('lowBound', Scalar.u32, 'How the low end is bounded, as stored.'),
    Col('highBound', Scalar.u32, 'How the high end is bounded, as stored.'),
    Col('frame', Scalar.u32, 'The index of the frame the range selects.'),
  ]),
  Tab('selector_string', "The entries of case structures' selector string pools.", [
    Col.span('text', 'The string, within `strings`'),
  ]),
  Tab('plot_name', "Graphs' plot-name records, grouped by owner.", [
    Col('owner', Scalar.u32, 'The row of `fp_graph`.'),
    Col.span('text', 'The name, within `strings`'),
  ]),
  Tab('plot_color', "Graphs' `plotColor` attributes, grouped by owner.", [
    Col('owner', Scalar.u32, 'The row of `fp_graph`.'),
    Col('rgb', Scalar.u32, 'The colour as `0xRRGGBB`.'),
  ]),
  Tab(
    'bd_constant',
    'The payload of a block-diagram constant.',
    [
      Col('present', Scalar.u8, '`BdConstantField` bits.'),
      Col.span('raw', "The flat bytes of the `constValue` attribute, within the heap's body"),
      Col('scalar', Scalar.u8, 'Whether the attribute is a scalar width rather than a counted payload.'),
      Col.span('text', "The attribute's string form, within `strings`"),
    ],
    present: [('raw', '`raw`.'), ('text', '`text`.')],
  ),
  Tab(
    'bd_frames',
    'The payload of a case, disable, event or stacked sequence structure.',
    [
      Col('present', Scalar.u8, '`BdFramesField` bits.'),
      Col('dIdx', Scalar.u32, 'The `dIdx` attribute.'),
      Col('defaultFrame', Scalar.u32, 'The `selectDefaultCase` attribute of a case structure with a default frame.'),
      Col.range('selectorRanges', "A case structure's rows of `selector_range`"),
      Col.range('selectorStrings', "A case structure's rows of `selector_string`"),
    ],
    present: [('dIdx', '`dIdx`.'), ('defaultFrame', '`defaultFrame`.')],
  ),
  Tab(
    'bd_signal',
    'The payload of a signal.',
    [
      Col('present', Scalar.u8, '`BdSignalField` bits.'),
      Col.span('wireTable', "The `compressedWireTable` attribute's flat bytes, within the heap's body"),
      Col('lastSignalKind', Scalar.u16, 'The `lastSignalKind` attribute.'),
    ],
    present: [('wireTable', '`wireTable`.'), ('lastSignalKind', '`lastSignalKind`.')],
  ),
  Tab(
    'bd_primitive',
    'The payload of a primitive node.',
    [
      Col('present', Scalar.u8, '`BdPrimitiveField` bits.'),
      Col('primResId', Scalar.u16, 'The `primResID` attribute.'),
    ],
    present: [('primResId', '`primResId`.')],
  ),
  Tab(
    'bd_foreign_call',
    'The payload of a Call Library Function node.',
    [
      Col('present', Scalar.u8, '`BdForeignCallField` bits.'),
      Col.span('libraryPath', "The path record's components joined by `/`, within `strings`"),
      Col.span('entryPoint', 'The symbol name record, within `strings`'),
    ],
    present: [('libraryPath', '`libraryPath`.'), ('entryPoint', '`entryPoint`.')],
  ),
  Tab(
    'fp_numeric_range',
    'The payload of a front-panel numeric or enum control.',
    [
      Col('present', Scalar.u8, '`FpNumericRangeField` bits.'),
      Col('min', Scalar.f64, 'The `stdNumMin` attribute.'),
      Col('max', Scalar.f64, 'The `stdNumMax` attribute.'),
    ],
    present: [('min', '`min`.'), ('max', '`max`.')],
  ),
  Tab('fp_graph', 'The payload of a front-panel graph or chart.', [
    Col.range('plotNames', "The graph's rows of `plot_name`"),
    Col.range('plotColors', "The graph's rows of `plot_color`"),
  ]),
];
