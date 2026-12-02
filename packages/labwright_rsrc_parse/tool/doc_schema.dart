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

enum Shape {
  scalar([''], ['']),
  rect(['Top', 'Left', 'Bottom', 'Right'], [' top edge', ' left edge', ' bottom edge', ' right edge']),
  range(['First', 'Count'], [': the first row', ': the number of rows']),
  span(['At', 'Len'], [': the offset of the first byte', ': the number of bytes']);

  const Shape(this.suffixes, this.docSuffixes);
  final List<String> suffixes;
  final List<String> docSuffixes;
}

class Col {
  const Col(this.name, this.type, this.doc, {this.of}) : shape = Shape.scalar;
  const Col.rect(this.name, this.type, this.doc) : shape = Shape.rect, of = null;
  const Col.range(this.name, this.doc) : shape = Shape.range, type = Scalar.u32, of = null;
  const Col.span(this.name, this.doc) : shape = Shape.span, type = Scalar.u32, of = null;
  final String name;
  final Scalar type;
  final String doc;
  final Shape shape;
  final String? of;
}

class Enumeration {
  const Enumeration(this.name, this.doc, this.values, {this.bits = false});
  final String name;
  final String doc;
  final List<(String, String)> values;
  final bool bits;
}

class Tab {
  const Tab(this.name, this.doc, this.columns, {this.present});
  final String name;
  final String doc;
  final List<Col> columns;
  final List<String>? present;
}

class Arena {
  const Arena(this.name, this.doc);
  final String name;
  final String doc;
}

class Limit {
  const Limit(this.name, this.value, this.doc);
  final String name;
  final int value;
  final String doc;
}

class Status {
  const Status(this.name, this.message);
  final String name;
  final String message;
}

class Flag {
  const Flag(this.name, this.doc);
  final String name;
  final String doc;
}

const arenas = [
  Arena('file', 'A copy of the bytes the document was parsed from.'),
  Arena('inflated', 'The inflated payloads of the compressed sections, back to back.'),
  Arena('strings', 'The text the parser derives from records, one byte per character.'),
  Arena('spanStrings', 'The text of the rows of `span_text`, one byte per character.'),
];

const limits = [
  Limit('maxFileBytes', 0xffffffff, 'The longest file a parse accepts: the offsets of the container are 32 bits.'),
  Limit(
    'maxInflatedBytes',
    64 * 1024 * 1024,
    'The most bytes `inflated` holds; an envelope that would pass it stays stored.',
  ),
  Limit(
    'maxPictureInflatedBytes',
    256 * 1024 * 1024,
    'The most bytes the compressed streams of one picture body inflate to while `lw_account_image` or '
        '`lw_account` counts it.',
  ),
  Limit('maxInstanceDepth', 8, 'How deep `lw_account` follows instance files that hold instance files.'),
  Limit('minObjectBytes', 9, 'The shortest object header: no heap body holds more objects than its bytes over this.'),
  Limit('minRecordBytes', 2, 'The shortest record: no heap body gives a table more rows than its bytes over this.'),
  Limit('minDescriptorBytes', 4, 'The head of a type descriptor: its length word, flag byte and type code.'),
  Limit('minPackedWordBytes', 2, 'The shortest packed word: no `TM80` body holds more words than its bytes over this.'),
  Limit(
    'maxValueDepth',
    128,
    'The deepest a flattened value of a data space nests: array elements, cluster members, typedef bases and '
        'variants within one another.',
  ),
  Limit(
    'valueStepsPerByte',
    16,
    'The values one parse lays out, in every data space and every bare tag value together, per byte of the file '
        'and its inflated payloads. A walk outside a parse has the same allowance over the bytes of its body.',
  ),
];

const statuses = [
  Status('ok', 'no error'),
  Status('outOfMemory', 'out of memory'),
  Status('tooLarge', 'larger than the 32-bit offsets of the container reach'),
  Status('tooSmall', 'too small to be an RSRC file'),
  Status('badMagic', 'not an RSRC/.vi file (bad magic)'),
  Status('infoOffsetOutOfRange', 'info section offset {detail} out of range'),
  Status('truncatedWord', 'truncated u32 at {detail}'),
  Status('implausibleBlockCount', 'implausible block count {detail}'),
  Status('badSectionSpan', 'loose section {detail} lies outside the bytes it names'),
  Status('noContainer', 'the document was built without a file to write into'),
  Status('editPayloadOutOfRange', 'edit {detail} takes more payload bytes than were given'),
  Status('regionOrder', 'unexpected region order of the data and info areas'),
  Status('infoTooSmall', 'info area too small for a subheader'),
  Status('implausibleBlockListRel', 'implausible blockListRel {detail}'),
  Status('blockListOutOfRange', 'block list out of range'),
  Status('blockEntriesOutOfRange', 'block list entries out of range'),
  Status('duplicateEdit', 'two edits of the section at secRel {detail}'),
  Status('noSectionToEdit', 'no section at secRel {detail} to edit'),
  Status('unaccountedMove', 'section at {detail} moved but no descriptor accounts for it'),
  Status('tooManyDescriptors', 'the block list reads {detail} section descriptors, more than the file holds'),
  Status('badTypeFrame', '{detail} names no frame of type descriptors'),
  Status('badTypeSpec', 'type code {detail} has no encoder for the words and texts given'),
  Status('typeTooLong', 'the descriptor, its label or an item of type code {detail} is longer than its length holds'),
  Status('badTypeEdit', 'the bytes do not frame a type pool, or edit {detail} names what it does not hold'),
];

const parseFlags = [
  Flag('heaps', 'Walk the `BDHb` and `FPHb` sections into the heap tables.'),
  Flag('spans', 'Frame every record of the walked heaps into `span`, decode it and grade how far it is decoded.'),
];

const emitFlags = [Flag('realign', 'Pad the sections after one that changed length to four-byte offsets.')];

const editFlags = [
  Flag('deflate', 'The payload is the inflated body; it is stored in the compressed envelope.'),
];

const checkFlags = [
  Flag('versioned', 'The body is read by the version word given; without it there is no version to go by.'),
];

const enumerations = [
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
  Enumeration('HeapDecodeTier', 'How much of a framed record of a heap is understood.', [
    ('semantic', "The record's meaning and value are decoded."),
    ('valueKindKnown', "The record's shape is known but not its meaning."),
    ('framed', 'The record is only sized.'),
  ]),
  Enumeration('HeapSpanKind', 'The record family a framed record of a heap belongs to.', [
    ('objectOpen', 'An object header: `id` is the class code, `value` the object id.'),
    ('reference', 'A reference to another object: `id` is the reference id, `value` the object id it names.'),
    (
      'property',
      'A property token: `id` is `op << 8 | subop`, `value` the first item of its typed list when `width` is not `none`.',
    ),
    ('groupOpen', 'A group open, a lead of `10`–`13` with a type tag at byte 3: `id` is the group tag.'),
    ('groupClose', 'A group close, a lead of `08`–`0b`: `id` is the group tag.'),
    ('record', 'A `c4` record: `id` is the opcode.'),
    ('attribute', 'An attribute: `id` is the attribute id, `(lead & 3) << 8 | id`.'),
    ('other', 'A framed record of no decoded family.'),
  ]),
  Enumeration('HeapValueWidth', 'How the value of a framed record is stored.', [
    ('none', 'No value is decoded.'),
    ('u8', 'One byte, in `value`.'),
    ('u16', 'Two bytes, in `value`.'),
    ('u24', 'Three bytes, in `value`.'),
    ('u32', 'Four bytes, in `value`.'),
    ('flag', 'No bytes: `value` is 1 or 0 by the lead of the attribute.'),
    ('f64', 'An eight-byte float, the payload.'),
    ('text', "Text, the record's row of `span_text`."),
    ('rect', 'Four signed 16-bit edges, the payload.'),
    ('counted', 'A counted payload that is not decoded further; `value` is its first byte, 0 when it is empty.'),
  ]),
  Enumeration('TypeFrame', 'How a run of type descriptors lies in the bytes that hold it.', [
    ('pool', 'A `VCTP` body: a `u32` count, the descriptors, then the top-level list to the end.'),
    (
      'inlinePool',
      'The frame of `pool` in the inline grammar of LabVIEW 8.5 and older, which omits the property byte of '
          'numerics and enumerations.',
    ),
    ('inlineRun', 'A counted run of descriptors in the inline grammar inside other bytes; what follows is not read.'),
  ]),
  Enumeration('TypeEdit', 'A change to the body of a type pool.', [
    ('append', 'Adds a descriptor after the last and counts it.'),
    ('replace', 'Puts a descriptor in place of the one at an index.'),
    ('topLevel', 'Replaces the top-level list.'),
  ]),
  Enumeration('TypeFault', 'Why a run of type descriptors was not decoded; a faulted run has no rows.', [
    ('none', 'The run decoded.'),
    ('truncated', 'The bytes end before the counts of a pool, or before a run starts.'),
    ('descriptorCount', 'The count names more descriptors than the bytes after it hold.'),
    ('descriptorExtent', 'A length word is shorter than a descriptor head or passes the end of the bytes.'),
    ('body', "A body passes the end of its descriptor."),
    ('bodyTail', 'An unlabelled descriptor of a fully decoded code continues past its body.'),
    (
      'label',
      'A labelled descriptor does not end with its Pascal label, padded with a zero byte to an even length, or a '
          'typedef carries one.',
    ),
    ('typedefComponents', 'A typedef names more path components than its bytes hold.'),
    ('topLevelList', 'The top-level list does not end the bytes.'),
  ]),
  Enumeration('TypeMapForm', 'Which layout the body of a `TM80` section takes.', [
    ('indexed', 'A count, an index shift and one flag word per entry, all packed words.'),
    (
      'inlined',
      'A zero word, a `u16` count, that many descriptors in the inline grammar, then a packed count of entries, each '
          'a packed type index and a packed flag word.',
    ),
  ]),
  Enumeration('TypeMapFault', 'Why the body of a `TM80` section was not decoded; a faulted map has no entries.', [
    ('none', 'The map decoded.'),
    ('truncated', 'The body is shorter than a word.'),
    ('count', 'The count word passes the end of the body, or counts more words than the bytes after it hold.'),
    ('word', 'A packed word passes the end of the body.'),
    ('tail', 'The words stop short of the end of the body.'),
    ('descriptors', 'The inline descriptors do not decode; the row `pool` holds their fault.'),
    ('entryIndex', 'An entry of the inline form names no inline descriptor.'),
  ]),
  Enumeration('TypeHeapForm', 'Which layout the body of a `DTHP` section takes.', [
    ('word', 'One `u16`, `heapTypeCount`; its role is not decoded.'),
    ('compact', 'Two `u16`: `heapTypeCount` and `firstTopLevelIndex`.'),
    (
      'inlined',
      'A pool in the inline grammar, the row `pool`, whose top-level list holds one inline descriptor index per '
          'heap entry.',
    ),
    ('retained', 'A body no other form covers; it is not decoded.'),
  ]),
  Enumeration('TypeHeapFault', 'Why the body of a `DTHP` section was not decoded.', [
    ('none', 'The body decoded, or is retained.'),
    ('truncated', 'The body is shorter than a word.'),
    ('descriptors', 'The descriptors of the inline form frame but do not decode; the row `pool` holds their fault.'),
    ('entryIndex', 'An entry of the inline form names no inline descriptor.'),
  ]),
  Enumeration(
    'DataSpaceFault',
    'Why the body of a `DFDS` section was not laid out; a faulted data space has no slots.',
    [
      ('none', 'The stored values tile the body.'),
      ('noVersion', 'The file has no `vers` section of four bytes or more to give the saving version.'),
      ('noMap', 'The file has no `TM80` section.'),
      ('noPool', 'The map is of the indexed form and the file has no `VCTP` section.'),
      ('context', 'The map, or the pool an indexed map needs, did not decode.'),
      (
        'entryType',
        'A storing entry names no top-level type, or a top-level type, member, element or client no descriptor.',
      ),
      ('value', 'A value, or a count or length inside one, passes the end of the body or is malformed.'),
      ('unstoredType', 'A value is asked of a type with no known flattened form.'),
      ('depth', 'Values nest deeper than `maxValueDepth`.'),
      ('tail', 'The stored values stop short of the end of the body.'),
      ('work', 'The values of the file are more than `valueStepsPerByte` allows.'),
    ],
  ),
  Enumeration('BlockFault', 'Why the body of a section does not fit the layout its tag declares.', [
    ('none', 'The fields tile the body, or the tag declares no layout.'),
    ('truncated', 'The body ends before a field every body holds.'),
    ('extent', 'A count or a length names more than the bytes after it hold.'),
    ('tail', 'The fields stop short of the end of the body.'),
    ('order', 'A run of rising words does not rise.'),
    ('value', 'A field holds a value its layout excludes.'),
    ('version', 'The layout reads by the version of the file, or of the member of a library, and there is none.'),
    ('types', 'The type descriptors do not decode; the row of `type_pool` for the section says why.'),
    (
      'variant',
      'A value stored bare does not walk as a flattened variant, or the values of the file are more than '
          '`valueStepsPerByte` allows; `faultAt` is where the walk stops.',
    ),
    (
      'unread',
      'The bodies of the sections before this one took as many bytes as the file and its inflated payloads hold, '
          'or the members of the library before the one that governs this section took as many as the file; the '
          'body was not read.',
    ),
    (
      'contentLimit',
      'A compressed stream of a picture did not inflate within what the streams before it left of '
          '`maxPictureInflatedBytes`; the count stops there and counts nothing.',
    ),
  ]),
  Enumeration('CodeFault', 'Why the `CODE` chunk of a `VICD` section is not located.', [
    ('none', 'The chunk is located and it, with its names, ends the body.'),
    ('header', 'The header does not decode; the row of `block_decode` says why.'),
    ('architecture', 'The architecture is none of `CodeArchitecture`.'),
    ('pointer', 'The body ends before the pointer to the chunk.'),
    ('outside', 'The pointer names a place before its own end or less than a bare chunk from the end of the body.'),
    ('tag', 'The chunk does not start with `CODE`.'),
    ('selfOffset', 'The chunk does not state its own offset.'),
    ('head', 'The body ends inside the head of a symbol table.'),
    ('count', 'The count names more names than the bytes after it hold.'),
    ('names', 'The names do not end where the body does.'),
  ]),
  Enumeration('CodeChunk', 'The form of the `CODE` chunk of a `VICD` section.', [
    ('bare32', '`CodeChunkBare32`: 20 bytes that end the body.'),
    ('bare64', '`CodeChunkBare64`: 40 bytes that end the body.'),
    ('table32', '`CodeTableHead32` and its names.'),
    ('table64', '`CodeTableHead64` and its names.'),
  ]),
  Enumeration(
    'AccountKey',
    'What `lw_account` counts of a file: where every byte of it goes, then how much of what its payloads hold a '
        'decoder accounts for. `header` through `compressed` sum to `file`; `inflatedDecoded` and '
        '`inflatedUndecoded` sum to `inflated`. The file of an instance in `VINS` is counted by its own parts in '
        'place of its payload.',
    [
      ('file', 'Bytes of the file.'),
      ('header', 'The 32-byte header of the file and of each instance file counted inside it.'),
      (
        'info',
        'The info area a parse reads: its copy of the header, the block list, and the descriptors and the names '
            'when the descriptors follow the block list back to back.',
      ),
      (
        'infoRetained',
        'The rest of the info area: the words between the header copy and the block list, and the '
            'bytes after the block list when no descriptor run follows it.',
      ),
      ('sectionLengths', 'The length word before each section payload.'),
      ('alignment', 'Zero bytes that pad the data area to a multiple of four before a section.'),
      ('gaps', 'Other bytes of the data area that no section holds.'),
      (
        'decoded',
        'Bytes of payloads stored plain that a decoder accounts for: the declared fields of a layout but the '
            'ranges it declares undecoded, the walked entries of a link info, the descriptors of a type pool '
            'but their undecoded tails, a type map, a data space laid out without a fault, the chunk of '
            'compiled code, the framing and checksums of a picture.',
      ),
      ('undecoded', 'The other bytes of payloads stored plain.'),
      ('compressed', 'Stored bytes of the payloads in a compressed envelope; what they hold is counted inflated.'),
      ('inflated', 'Bytes the compressed payloads inflate to.'),
      (
        'inflatedDecoded',
        'Bytes of inflated payloads a decoder accounts for, as `decoded`; of a heap, the bytes its framed records '
            'grade `semantic` or `valueKindKnown`.',
      ),
      ('inflatedUndecoded', 'The other bytes of inflated payloads.'),
      (
        'imageCompressed',
        'Bytes of the zlib streams of pictures that inflate, counted in `undecoded` or `inflatedUndecoded`.',
      ),
      ('imageInflated', 'Bytes those streams inflate to.'),
      ('sections', 'Section payloads counted, the ones of instance files among them.'),
      ('instanceFiles', 'Instance files counted by their own parts.'),
      (
        'instanceFilesRefused',
        'Instance files that do not parse or lie deeper than `maxInstanceDepth`, counted `undecoded`.',
      ),
    ],
  ),
  Enumeration('LinkWalk', 'How far the entries of a link info were walked.', [
    ('walked', 'Every entry is walked and the last one ends at the terminator.'),
    (
      'stopped',
      'The walk stops at `undecodedAt`: at an entry of a kind or a shape the grammar does not know, or because '
          'no place of the first entry walks. The bytes from there to the terminator are not decoded.',
    ),
    ('unversioned', 'There is no version to read the entries by; none is walked.'),
    ('short', 'The body is shorter than a header, a count and a terminator.'),
    ('unread', 'The bodies before this one took as many bytes as the file and its inflated payloads hold.'),
  ]),
  Enumeration('LinkStart', 'Where the first entry of a link info lies.', [
    ('plain', 'After the count word at offset 6.'),
    (
      'library',
      "After the file's qualified name padded to an even length, a counted run of u16 words and the count word: "
          'a form only files saved before LabVIEW 14 take.',
    ),
  ]),
  Enumeration('TypeShape', 'The body grammar a type code selects.', [
    ('empty', 'No body: void, boolean, C string, variant and the bare pointer.'),
    (
      'numeric',
      'A property byte, absent in the inline grammar outside a variant: `value` when `property` is present.',
    ),
    (
      'enumeration',
      'A count of Pascal items padded to an even length, the rows of `texts`, then a property byte as for a numeric.',
    ),
    ('unit', 'A numeric with units; the body is not decoded.'),
    ('string', 'A maximum length word, `value`: `0xFFFFFFFF` when unbounded.'),
    ('tag', 'A maximum length word and a tag kind, `value`; the rest is not decoded.'),
    (
      'array',
      'A dimension count, one size per dimension, the rows of `words`, and the element\'s pool index, `value`.',
    ),
    ('cluster', 'A member count and one pool index per member, the rows of `words`.'),
    ('measureData', 'A flavor word, `value`.'),
    (
      'refnum',
      'A kind word, `value`, then a client count and one pool index per client, the rows of `words` when `clients` '
          'is present; the rest is not decoded, but for the qualified name of a class, the rows of `texts`.',
    ),
    ('pointerTo', 'The pool index of the target, `value`.'),
    ('function', 'A parameter count and one pool index per parameter, the rows of `words`; the rest is not decoded.'),
    (
      'typedef',
      'An id word, `value`, a count of Pascal path components, the rows of `texts`, then the base descriptor '
          'inline to the end, the row `base`.',
    ),
    ('polyVi', 'An id word, `value`.'),
    ('unknown', 'A code whose body is not decoded.'),
  ]),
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
  ]),
  Tab('block', 'One row per block-list entry present in the file: one more than the stored count.', [
    Col('tag', Scalar.u32, 'The 4CC, big-endian.'),
    Col('sectionCountMinus1', Scalar.u32, 'The stored count word: one less than the sections.'),
    Col('descRel', Scalar.u32, "Offset of the block's first descriptor, counted from the block list."),
  ]),
  Tab('section', 'Every section whose payload lies in the file, in block order and descriptor order within a block.', [
    Col('tag', Scalar.u32, 'The 4CC of the block, big-endian.'),
    Col('index', Scalar.u32, "Position among the block's descriptors."),
    Col('sectionId', Scalar.i32, "The `i32` at 0 of the descriptor: the section's id, rising along a block."),
    Col(
      'nameOffset',
      Scalar.u32,
      "The `u32` at 4 of the descriptor: where the section's name starts in the name table, `0xFFFFFFFF` without one.",
    ),
    Col.span(
      'name',
      'The name within the file, the characters of the Pascal string at `nameOffset` of the name table; empty for a '
          'section without a name or when no string fits there',
    ),
    Col('word16', Scalar.u32, 'The `u32` at 16 of the descriptor; not yet decoded.'),
    Col('secRel', Scalar.u32, "Offset of the section's length word within the data area."),
    Col.span('stored', 'The payload as stored, after its length word, within the file.'),
    Col.span('body', 'The payload inflated: within `inflated` when `compressed`, else the stored span.'),
    Col('compressed', Scalar.u8, 'Whether the stored payload is a verified compressed envelope.'),
  ]),
  Tab('heap', 'One row per `BDHb` or `FPHb` section of at least six bytes, block diagrams first.', [
    Col('section', Scalar.u32, 'The row of `section` the heap was read from.', of: 'section'),
    Col('kind', Scalar.u8, 'A `HeapKind`.', of: 'HeapKind'),
    Col.range('objects', "The heap's rows of `object`"),
    Col.range('spans', "The heap's rows of `span`, none unless the parse framed spans"),
    Col(
      'framedEnd',
      Scalar.u32,
      'Where the framing of records stopped within the body: its length when every record framed. Set with the spans.',
    ),
    Col(
      'semanticBytes',
      Scalar.u32,
      'The bytes graded `semantic`: the records of that tier less the payloads of their counted attributes.',
    ),
    Col(
      'valueKindBytes',
      Scalar.u32,
      'The bytes graded `valueKindKnown`: the records of that tier and the payloads of `semantic` counted attributes.',
    ),
  ]),
  Tab('span', 'One row per framed record of each heap whose spans the parse framed, in body order.', [
    Col.span('bytes', "The record, within the heap's body"),
    Col('tier', Scalar.u8, 'A `HeapDecodeTier`.', of: 'HeapDecodeTier'),
    Col('kind', Scalar.u8, 'A `HeapSpanKind`.', of: 'HeapSpanKind'),
    Col('width', Scalar.u8, 'A `HeapValueWidth`.', of: 'HeapValueWidth'),
    Col('headerLen', Scalar.u8, 'The bytes of the record ahead of its payload.'),
    Col('id', Scalar.u16, 'What the record is among its kind, see `HeapSpanKind`.'),
    Col(
      'object',
      Scalar.i32,
      'The row of the object a header opens, else of the innermost object open at the record; -1 outside every object.',
      of: 'object',
    ),
    Col('value', Scalar.u32, 'The value, where `width` stores it here.'),
  ]),
  Tab('span_text', 'The text of the framed records that carry one, in `span` order.', [
    Col('span', Scalar.u32, 'The row of `span`.', of: 'span'),
    Col.span(
      'text',
      'The text of a `c4` record or a string attribute, or the bytes of an integer attribute read as characters, '
          'within `spanStrings`',
    ),
  ]),
  Tab(
    'object',
    'One row per heap object, every heap in `heap` order and each heap in record order. Offsets are '
        "within the heap's body.",
    [
      Col('oid', Scalar.u32, 'The object id the header declares.'),
      Col('classCode', Scalar.u16, 'The class code the header declares.'),
      Col('parent', Scalar.i32, 'The row of the enclosing object, -1 for a root.', of: 'object'),
      Col('offset', Scalar.u32, 'Offset of the object header.'),
      Col('end', Scalar.u32, "Where the object's records end."),
      Col('typeEvidence', Scalar.u8, '`TypeEvidence` bits.', of: 'TypeEvidence'),
      Col('termCount', Scalar.u32, 'The number of size records.'),
      Col('objFlags', Scalar.u32, 'The `objFlags` attribute.'),
      Col('typeDescIdx', Scalar.u32, 'The `typeDescIndex` attribute.'),
      Col.rect('termBounds', Scalar.i16, 'The `termBounds` attribute of a block-diagram object:'),
      Col(
        'refsEnd',
        Scalar.u32,
        "One past the object's last row of `ref`; its first is the previous object's end, 0 for the first object.",
      ),
      Col('payload', Scalar.i32, "The row of the table the object's class selects, -1 for a class with none."),
      Col(
        'bounds',
        Scalar.i32,
        "The object's row of `object_bounds`, -1 without a bounds record.",
        of: 'object_bounds',
      ),
      Col('color', Scalar.i32, "The object's row of `object_color`, -1 without a colour.", of: 'object_color'),
      Col('detail', Scalar.i32, "The object's row of `object_detail`, -1 without one.", of: 'object_detail'),
    ],
    present: ['objFlags', 'typeDescIdx', 'termBounds'],
  ),
  Tab('object_bounds', "One row per object with a bounds record, in the order of the records.", [
    Col.rect('bounds', Scalar.i16, "The bounds record, relative to the parent's origin:"),
    Col.rect('absBounds', Scalar.i32, "The bounds shifted by every ancestor's origin:"),
    Col('offset', Scalar.u32, "Offset of the bounds record's payload."),
  ]),
  Tab(
    'object_color',
    'One row per object with a colour attribute that is not transparent, in the order of the first such record of each.',
    [
      Col('bgRgb', Scalar.u32, 'The `backgroundColor` attribute as `0xRRGGBB`.'),
      Col('fgRgb', Scalar.u32, 'The `fgColor` attribute as `0xRRGGBB`.'),
      Col('contentRgb', Scalar.u32, 'The `contentColor` attribute as `0xRRGGBB`.'),
      Col('chromeRgb', Scalar.u32, 'The `structColor` (block diagram) or `borderColor` (front panel) attribute.'),
    ],
    present: ['bgRgb', 'fgRgb', 'contentRgb', 'chromeRgb'],
  ),
  Tab(
    'object_detail',
    'One row per object with any of these fields, in the order the first of each is set: a field by its record, '
        'text runs by the close of their group.',
    [
      Col('labelOffset', Scalar.u32, 'Offset of the caption record, header included.'),
      Col('labelLength', Scalar.u32, 'Byte length of the caption record.'),
      Col.span('label', 'The caption, else the `shortText` attribute, within `strings`'),
      Col.span('helpText', 'The description record, within `strings`'),
      Col.span('displayFormat', 'The `formatStyle` attribute, within `strings`'),
      Col('labelModeWord', Scalar.u32, 'The `cosmColorB` word of a label.'),
      Col('arrayIndex', Scalar.u32, 'The displayed element index of an array container.'),
      Col.range('textRuns', "The object's rows of `text_run`"),
      Col.range('items', "The object's rows of `item`"),
      Col('termBmp', Scalar.u32, 'The `termBMPs` attribute of a block-diagram object.'),
      Col('conNum', Scalar.u32, 'The `conNum` attribute of a front-panel data object.'),
    ],
    present: ['labelRecord', 'label', 'helpText', 'displayFormat', 'labelModeWord', 'arrayIndex', 'termBmp', 'conNum'],
  ),
  Tab('ref', "Every reference record, grouped by owner in owner order, each owner's in record order.", [
    Col('owner', Scalar.u32, 'The row of `object` that carries the reference.', of: 'object'),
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
    Col('owner', Scalar.u32, 'The row of `fp_graph`.', of: 'fp_graph'),
    Col.span('text', 'The name, within `strings`'),
  ]),
  Tab('plot_color', "Graphs' `plotColor` attributes, grouped by owner.", [
    Col('owner', Scalar.u32, 'The row of `fp_graph`.', of: 'fp_graph'),
    Col('rgb', Scalar.u32, 'The colour as `0xRRGGBB`.'),
  ]),
  Tab(
    'bd_constant',
    'The payload of a block-diagram constant.',
    [
      Col.span('raw', "The flat bytes of the `constValue` attribute, within the heap's body"),
      Col('scalar', Scalar.u8, 'Whether the attribute is a scalar width rather than a counted payload.'),
      Col.span('text', "The attribute's string form, within `strings`"),
    ],
    present: ['raw', 'text'],
  ),
  Tab(
    'bd_frames',
    'The payload of a case, disable, event or stacked sequence structure.',
    [
      Col('dIdx', Scalar.u32, 'The `dIdx` attribute.'),
      Col('defaultFrame', Scalar.u32, 'The `selectDefaultCase` attribute of a case structure with a default frame.'),
      Col.range('selectorRanges', "A case structure's rows of `selector_range`"),
      Col.range('selectorStrings', "A case structure's rows of `selector_string`"),
    ],
    present: ['dIdx', 'defaultFrame'],
  ),
  Tab(
    'bd_signal',
    'The payload of a signal.',
    [
      Col.span('wireTable', "The `compressedWireTable` attribute's flat bytes, within the heap's body"),
      Col('lastSignalKind', Scalar.u16, 'The `lastSignalKind` attribute.'),
    ],
    present: ['wireTable', 'lastSignalKind'],
  ),
  Tab(
    'bd_primitive',
    'The payload of a primitive node.',
    [
      Col('primResId', Scalar.u16, 'The `primResID` attribute.'),
    ],
    present: ['primResId'],
  ),
  Tab(
    'bd_foreign_call',
    'The payload of a Call Library Function node.',
    [
      Col.span('libraryPath', "The path record's components joined by `/`, within `strings`"),
      Col.span('entryPoint', 'The symbol name record, within `strings`'),
    ],
    present: ['libraryPath', 'entryPoint'],
  ),
  Tab(
    'fp_numeric_range',
    'The payload of a front-panel numeric or enum control.',
    [
      Col('min', Scalar.f64, 'The `stdNumMin` attribute.'),
      Col('max', Scalar.f64, 'The `stdNumMax` attribute.'),
    ],
    present: ['min', 'max'],
  ),
  Tab('fp_graph', 'The payload of a front-panel graph or chart.', [
    Col.range('plotNames', "The graph's rows of `plot_name`"),
    Col.range('plotColors', "The graph's rows of `plot_color`"),
  ]),
  Tab(
    'type_pool',
    'One row per run of type descriptors: when the parse decodes types, every `VCTP` section in `section` order, '
        'then the inline run of every `TM80` section that holds one, then the inline pool of every `DTHP` section '
        'that holds one; or the run a document was built from.',
    [
      Col('section', Scalar.u32, 'The row of `section` whose body holds the run.', of: 'section'),
      Col('frame', Scalar.u8, 'A `TypeFrame`.', of: 'TypeFrame'),
      Col('fault', Scalar.u8, 'A `TypeFault`.', of: 'TypeFault'),
      Col('faultAt', Scalar.u32, 'Where in the body the fault lies; 0 without one.'),
      Col.range('types', "The descriptors an index names, in order: the run's first rows of `type`"),
      Col.range('bases', "The inline bases of the run's typedefs: the rows of `type` after `types`"),
      Col.span('descriptors', "The descriptors, back to back, within the section's body"),
      Col.range('topLevel', 'The top-level list of a pool, one pool index per row of `type_word`'),
    ],
  ),
  Tab(
    'type',
    "One row per type descriptor, grouped by run. Offsets are within the body of the run's section.",
    [
      Col.span(
        'bytes',
        "The descriptor; an inline base runs to the end of its typedef whatever its length word says",
      ),
      Col('code', Scalar.u8, 'The type code, see `ViTypeCode`.'),
      Col('flags', Scalar.u8, 'The flag byte; `0x40` marks a label.'),
      Col('shape', Scalar.u8, 'A `TypeShape`.', of: 'TypeShape'),
      Col('bodyEnd', Scalar.u32, 'Where the decoded body ends; the bytes from here to the label are not decoded.'),
      Col.span('label', "The label's text; empty at the descriptor's end without one"),
      Col('value', Scalar.u32, 'The word the shape names, see `TypeShape`; 0 for a shape with none.'),
      Col.range('words', "The descriptor's rows of `type_word`"),
      Col.range('texts', "The descriptor's rows of `type_text`"),
      Col('base', Scalar.i32, "The row of a typedef's inline base, -1 for any other shape.", of: 'type'),
    ],
    present: ['property', 'clients'],
  ),
  Tab('type_word', 'The counted words of descriptors and the top-level lists of pools, in the order stored.', [
    Col('value', Scalar.u32, 'A pool index, or the size of an array dimension: `0xFFFFFFFF` when variable.'),
  ]),
  Tab('type_text', 'The counted texts of descriptors, in the order stored.', [
    Col.span('text', "An enumeration item, a typedef path component or a component of a class name, within the body"),
  ]),
  Tab('type_map', 'One row per `TM80` section in `section` order, when the parse decodes types.', [
    Col('section', Scalar.u32, 'The row of `section` the map was read from.', of: 'section'),
    Col('form', Scalar.u8, 'A `TypeMapForm`.', of: 'TypeMapForm'),
    Col('fault', Scalar.u8, 'A `TypeMapFault`.', of: 'TypeMapFault'),
    Col('faultAt', Scalar.u32, 'Where in the body the fault lies; 0 without one.'),
    Col(
      'indexShift',
      Scalar.u32,
      'The second word of the indexed form: the entry at position `p` is the top-level type `indexShift + p` of '
          'the pool, counted from 1. 0 in the inline form.',
    ),
    Col.range('entries', "The map's rows of `type_map_entry`"),
    Col(
      'pool',
      Scalar.i32,
      'The row of `type_pool` that holds the descriptors of the inline form, -1 in the indexed form.',
      of: 'type_pool',
    ),
  ]),
  Tab('type_map_entry', 'The entries of the type maps, grouped by map in the order stored.', [
    Col('typeIndex', Scalar.u32, 'The inline descriptor the entry names; 0 in the indexed form, which stores none.'),
    Col('flags', Scalar.u32, 'The data-space role bits of the entry.'),
  ]),
  Tab('type_heap', 'One row per `DTHP` section in `section` order, when the parse decodes types.', [
    Col('section', Scalar.u32, 'The row of `section` the table was read from.', of: 'section'),
    Col('form', Scalar.u8, 'A `TypeHeapForm`.', of: 'TypeHeapForm'),
    Col('fault', Scalar.u8, 'A `TypeHeapFault`.', of: 'TypeHeapFault'),
    Col('faultAt', Scalar.u32, 'Where in the body the fault lies; 0 without one.'),
    Col('heapTypeCount', Scalar.u32, 'The first word of the word and compact forms; 0 in the others.'),
    Col(
      'firstTopLevelIndex',
      Scalar.u32,
      'The second word of the compact form: the top-level index, counted from 1, of the first heap type. 0 in the '
          'others.',
    ),
    Col(
      'pool',
      Scalar.i32,
      'The row of `type_pool` that holds the inline form, -1 in the others.',
      of: 'type_pool',
    ),
  ]),
  Tab('data_space', 'One row per `DFDS` section in `section` order, when the parse decodes types.', [
    Col('section', Scalar.u32, 'The row of `section` the data space was read from.', of: 'section'),
    Col('fault', Scalar.u8, 'A `DataSpaceFault`.', of: 'DataSpaceFault'),
    Col('faultAt', Scalar.u32, 'Where in the body the fault lies; 0 without one.'),
    Col(
      'map',
      Scalar.i32,
      'The row of `type_map` the space is laid out by: the last `TM80` section with the index of this one, else '
          'the first one; -1 without any.',
      of: 'type_map',
    ),
    Col(
      'pool',
      Scalar.i32,
      'The row of `type_pool` whose descriptors the entries name: the first `VCTP` section for an indexed map, '
          'the inline run of an inline one; -1 without one.',
      of: 'type_pool',
    ),
    Col('version', Scalar.u32, 'The version word of the first `vers` section; 0 without one.'),
    Col.range('slots', "The space's rows of `data_space_slot`"),
  ]),
  Tab(
    'data_space_slot',
    'One row per entry of a type map whose whole value a data space stores, grouped by space in map order. The '
        'values of the cluster members a special flag stores lie between slots.',
    [
      Col('entry', Scalar.u32, 'The position of the entry in its map.'),
      Col(
        'topLevel',
        Scalar.u32,
        "For an indexed map, the position of the entry's type in the top-level list of the pool, from 0; for an "
            'inline map, its descriptor index.',
      ),
      Col.span('bytes', "The flattened value, within the section's body"),
    ],
  ),
  Tab('block_decode', 'One row per row of `section`, in the same order, when the parse decodes blocks.', [
    Col('layout', Scalar.u8, 'A `BlockLayout`: the layout the tag declares.', of: 'BlockLayout'),
    Col('fault', Scalar.u8, 'A `BlockFault`.', of: 'BlockFault'),
    Col('faultAt', Scalar.u32, 'Where in the body the fault lies; 0 without one.'),
    Col('end', Scalar.u32, 'How far the fields reach: the length of the body when they tile it.'),
    Col('undecoded', Scalar.u32, 'The bytes before `end` that lie in fields the layout declares undecoded.'),
    Col.range(
      'items',
      "The section's rows of `block_item`: one per field that follows a field the data sizes, then one per "
          'element of each run of elements the data sizes, in body order',
    ),
  ]),
  Tab('block_item', 'Where the fields and run elements the data places lie, grouped by section.', [
    Col('at', Scalar.u32, "The offset of the field or element within the section's body."),
  ]),
  Tab('link_info', 'One row per `LIvi`, `LIbd`, `LIfp` and `LIds` section, in `section` order.', [
    Col('section', Scalar.u32, 'The row of `section` the link info was read from.', of: 'section'),
    Col('walk', Scalar.u8, 'A `LinkWalk`: how far the entries were walked.', of: 'LinkWalk'),
    Col('start', Scalar.u8, 'A `LinkStart`: which place of the first entry the walk took.', of: 'LinkStart'),
    Col('entriesAt', Scalar.u32, 'Where the first entry starts within the body, after the count word.'),
    Col('entryCount', Scalar.u32, 'The entries the count word states.'),
    Col(
      'undecodedAt',
      Scalar.u32,
      'Where the walk stops: the offset of the terminator when every entry is walked, else the start of the '
          'bytes up to the terminator that are not decoded.',
    ),
    Col.range('entries', "The section's rows of `link_entry`, the entries walked"),
  ]),
  Tab('link_entry', 'Every walked entry of a link info, grouped by section in body order.', [
    Col('at', Scalar.u32, "Where the entry starts within the section's body."),
    Col('end', Scalar.u32, 'Where the entry ends.'),
    Col('kind', Scalar.u32, 'The four-character kind, a `LinkKind` tag.'),
    Col(
      'qualifiedNameAt',
      Scalar.u32,
      'Where the qualified name of the linked resource starts, a u32 count and that many Pascal strings; 0 for '
          'a kind that names none.',
    ),
    Col('pathAt', Scalar.u32, 'Where the path record of the linked resource starts; 0 for a kind that carries none.'),
    Col(
      'pathLen',
      Scalar.u32,
      'The bytes of the `PTH0` path at `pathAt`; 0 when the record is empty, of another form or does not '
          'decode as a path.',
    ),
  ]),
  Tab(
    'instance',
    'One row per section of a `VINS` block that holds a VI file, in section order: the instance VIs of the '
        "caller's Express VIs. The file is the stored payload of `section`, a whole VI the caller may parse.",
    [
      Col('section', Scalar.u32, 'The row of `section` that holds the file.', of: 'section'),
      Col(
        'directory',
        Scalar.u32,
        'The row of `section` of the directory of the block, the section before the files that decodes as one; '
            'meaningful when `slotAt` is not 0.',
        of: 'section',
      ),
      Col(
        'slotAt',
        Scalar.u32,
        "Where the slot of the instance starts within the directory's body: the slot of its position among the "
            'files of the block; 0 when the block has no directory or the directory lists fewer.',
      ),
    ],
  ),
  Tab('compiled_code', 'One row per `VICD` section, in `section` order.', [
    Col('section', Scalar.u32, 'The row of `section` the code was read from.', of: 'section'),
    Col('fault', Scalar.u8, 'A `CodeFault`.', of: 'CodeFault'),
    Col('faultAt', Scalar.u32, 'Where in the body the fault lies; 0 without one.'),
    Col('chunk', Scalar.u8, 'A `CodeChunk`: the form of the chunk; meaningful without a fault.', of: 'CodeChunk'),
    Col('pointerAt', Scalar.u32, 'Where the pointer to the chunk lies: 28, 32, 36 or 40; 0 before it is known.'),
    Col('chunkAt', Scalar.u32, 'Where the `CODE` chunk starts, the value of the pointer; 0 before it is read.'),
    Col.range('symbols', "The section's rows of `code_symbol`, the names of its symbol table"),
  ]),
  Tab('code_symbol', 'Every name of the symbol table of a `VICD` section, grouped by section in body order.', [
    Col('at', Scalar.u32, "Where the u32le length of the name starts within the section's body."),
  ]),
];
