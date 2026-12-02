enum Word {
  u8('U8', 1, false),
  u16('U16', 2, true),
  u32('U32', 4, true),
  i16('I16', 2, true),
  i32('I32', 4, true);

  const Word(this.dartField, this.size, this.hasEndian);
  final String dartField;
  final int size;
  final bool hasEndian;
}

enum Access { none, read, write }

class Extent {
  const Extent.length(int this.length)
    : count = null,
      run = null,
      offset = null,
      until = null,
      last = null,
      lastMember = null,
      sized = null;
  const Extent.count(String this.count)
    : length = null,
      run = null,
      offset = null,
      until = null,
      last = null,
      lastMember = null,
      sized = null;
  const Extent.rest()
    : length = null,
      count = null,
      run = null,
      offset = null,
      until = null,
      last = null,
      lastMember = null,
      sized = null;
  const Extent.located(String this.run, String this.offset)
    : length = null,
      count = null,
      until = null,
      last = null,
      lastMember = null,
      sized = null;
  const Extent.until(String this.until, String this.last)
    : length = null,
      count = null,
      run = null,
      offset = null,
      lastMember = null,
      sized = null;
  const Extent.untilMember(String this.until, String this.lastMember)
    : length = null,
      count = null,
      run = null,
      offset = null,
      last = null,
      sized = null;
  const Extent.sized(String this.sized)
    : length = null,
      count = null,
      run = null,
      offset = null,
      until = null,
      last = null,
      lastMember = null;
  final int? length;
  final String? count;
  final String? run;
  final String? offset;
  final String? until;
  final String? last;
  final String? lastMember;
  final String? sized;
  bool get isRest => length == null && count == null && run == null && until == null && sized == null;
}

class Product {
  const Product(this.factors, {required this.over});
  final List<String> factors;
  final int over;
}

sealed class Fld {
  const Fld(this.name, this.doc, {this.as, this.access = Access.read, this.optional = false});
  final String name;
  final String doc;
  final String? as;
  final Access access;
  final bool optional;
}

final class Int extends Fld {
  const Int(
    super.name,
    this.word,
    super.doc, {
    this.little = false,
    this.of,
    this.flags,
    this.equals,
    this.repeats,
    this.product,
    this.spansRest = false,
    this.multipleOf,
    super.as,
    super.access,
    super.optional,
  });
  final Word word;
  final bool little;
  final String? of;
  final String? flags;
  final int? equals;
  final String? repeats;
  final Product? product;
  final bool spansRest;
  final int? multipleOf;
}

final class Const extends Fld {
  const Const(super.name, this.bytes, super.doc) : text = null, super(access: Access.none);
  const Const.text(super.name, String this.text, super.doc) : bytes = null, super(access: Access.none);
  final List<int>? bytes;
  final String? text;
  List<int> get value => bytes ?? text!.codeUnits;
}

final class VersionWord extends Fld {
  const VersionWord(super.name, super.doc, {super.as, super.access});
}

final class Float extends Fld {
  const Float(super.name, super.doc, {this.little = false, super.as, super.access, super.optional});
  final bool little;
}

final class Bytes extends Fld {
  const Bytes(super.name, super.doc, this.extent, {this.zeroFill, super.as, super.access, super.optional});
  final Extent extent;
  final ZeroFill? zeroFill;
}

class ZeroFill {
  const ZeroFill({required this.from, required this.unit});
  final String from;
  final int unit;
}

final class Unknown extends Fld {
  const Unknown(super.name, super.doc, this.extent, {this.lead, super.as, super.access = Access.none, super.optional});
  final Extent extent;
  final int? lead;
}

final class Words extends Fld {
  const Words(
    super.name,
    this.word,
    super.doc,
    this.extent, {
    this.little = false,
    this.rising = false,
    this.stride = 1,
    this.indexed = false,
    super.access = Access.none,
    super.optional,
  });
  final Word word;
  final Extent extent;
  final bool little;
  final bool rising;
  final int stride;
  final bool indexed;
}

final class PStr extends Fld {
  const PStr(super.name, super.doc, {this.slot, super.as, super.access, super.optional});
  final int? slot;
}

final class PStrs extends Fld {
  const PStrs(super.name, super.doc, this.extent, {this.indexed = false, super.as, super.access = Access.none});
  final Extent extent;
  final bool indexed;
}

final class Records extends Fld {
  const Records(
    super.name,
    this.record,
    super.doc,
    this.extent, {
    this.indexed = false,
    super.as,
    super.access = Access.none,
  });
  final Rec record;
  final Extent extent;
  final bool indexed;
}

final class Variant extends Fld {
  const Variant(
    super.name,
    super.doc, {
    required this.bareFrom,
    required this.lengthPrefixedFrom,
    super.as,
    super.access,
  });
  final (int major, int minor) bareFrom;
  final (int major, int minor) lengthPrefixedFrom;
}

final class Types extends Fld {
  const Types(super.name, super.doc, {required this.pooledFrom, required this.topLevel}) : super(access: Access.none);
  final (int major, int minor) pooledFrom;
  final int topLevel;
}

class Rec {
  const Rec(this.name, this.doc, this.fields);
  final String name;
  final String doc;
  final List<Fld> fields;
}

sealed class Form {
  const Form();
}

final class BodyLength extends Form {
  const BodyLength(this.length);
  final int length;
}

final class LengthField extends Form {
  const LengthField(this.field);
  final String field;
}

final class SignatureAt extends Form {
  const SignatureAt(this.offset, this.bytes);
  final int offset;
  final List<int> bytes;
}

class Block {
  const Block(this.name, this.tags, this.title, this.doc, this.fields, {this.family, this.form, this.handView});
  final String name;
  final List<String> tags;
  final String title;
  final String doc;
  final List<Fld> fields;
  final String? family;
  final Form? form;
  final String? handView;
  String get layout => name[2].toLowerCase() + name.substring(3);
}

const blocks = [
  Block(
    'ViMaxUid',
    ['MUID'],
    'Maximum UID',
    "The highest object id the VI's heaps use: equal to the largest `FPHb` or `BDHb` object id in "
        '8297 of 8315 corpus files. Of the rest, 14 LabVIEW 8.6 files keep their heaps in the `FPHc` and '
        '`BDHc` form, which is not decoded; three have block-diagram heaps the walk leaves mostly unread;'
        " and one LabVIEW 8.5 file's ids stop 6 short of it.",
    [Int('maxUid', Word.u32, 'The highest object id in the heaps.', access: Access.write)],
  ),
  Block(
    'ViConnectorPaneData',
    ['CPD2'],
    'Connector Pane Data',
    "One u16 that repeats `CPC2`'s type index in every corpus file that carries it (53, most saved by"
        ' LabVIEW 2012); why it exists is not decoded.',
    [Int('typeIndex', Word.u16, "1-based index among the VCTP top-level types, the same as CPC2's.")],
  ),
  Block(
    'ViTitle',
    ['TITL'],
    'Window Title',
    "The front panel's window title when it is not the VI's name, from VI Properties » Window "
        'Appearance; 898 of 8316 VIs carry one, and 864 of those differ from the file name.',
    [PStr('title', 'The window title.', as: 'text')],
  ),
  Block(
    'ViSignature',
    ['RTSG', 'OBSG', 'CCSG'],
    'Run-Time, Object and Compiled-Code Signatures',
    'One 16-byte digest each; none is the MD5 of any block or of the file. `RTSG` is in every VI: '
        'zero in 657 of 8315, otherwise near-unique per VI, though sibling VIs with the same data space '
        'can share it. `OBSG` (LabVIEW 8 to 13) is unique per VI. `CCSG` (LabVIEW 8 to 12) takes only six'
        ' values over 594 files, one per compiler build, so it signs the compiler rather than the VI.',
    [Bytes('digest', 'The digest; how it is derived is not decoded.', Extent.length(16))],
  ),
  Block(
    'ViSourceSignature',
    ['SCSR'],
    'Source Signature',
    'A little-endian version word, 1 in all but two LabVIEW 8.6 files, and a 16-byte digest that does'
        ' not sign the VI: it is one constant in 3217 of 3304 files across LabVIEW 11 to 25, zero before '
        'LabVIEW 11, and one of a few other values in VIs saved for RT and FPGA targets.',
    [
      Int('version', Word.u32, 'Always 1.', little: true),
      Bytes('digest', 'The digest; what it signs is not decoded.', Extent.length(16)),
    ],
  ),
  Block(
    'ViDldrRecord',
    ['DLDR'],
    'DLDR Record',
    'An in-memory structure of seven 32-bit slots written to the file verbatim. The one LabVIEW 7.1 '
        'file in the corpus saves it live: slots 0, 2, 3 and 6 hold distinct values of pointer shape '
        '(`0x0153b4e8` and three within 80 KB of it) and slots 1, 4 and 5 are 0. Every later version '
        'saves it cleared: slot 0 holds 1 and the rest 0, in all 4161 other files. What the slots address'
        ' is not decoded and cannot be from saved files alone; more LabVIEW 7.x saves would show whether '
        'the pointer pattern is stable, not what it points at. The record is present in every standard VI'
        ' that carries `DFDS`, absent from the 96 global, polymorphic and control VIs that carry `DFDS`, '
        "and present in one polymorphic VI. Neither the expansion of the tag nor the slots' roles is "
        'attested; pylabview reads the same 28 bytes as two words and 20 opaque bytes under the guess '
        '"DataLog Data Record".',
    [
      Words(
        'slots',
        Word.u32,
        'Pointer-sized slots: live 32-bit pointers in the LabVIEW 7.1 file, else 1 then six zeros; roles TODO.',
        Extent.length(7),
        indexed: true,
      ),
    ],
  ),
  Block(
    'ViLinkEntryWords',
    ['FPEx', 'BDEx'],
    'Front-Panel and Block-Diagram Link Extras',
    "One u32 per entry of the section's link info, `LIfp` for `FPEx` and `LIbd` for `BDEx`: the count"
        " repeats the link info's entry count in every one of the 4783 corpus files that carry the pair, "
        'and every word is zero. Every file saved by LabVIEW 2019 or later carries both blocks; earlier '
        'files rarely do.',
    [
      Int('count', Word.u32, "The link info's entry count."),
      Words('words', Word.u32, "The entry's word, zero in every corpus file.", Extent.count('count'), indexed: true),
    ],
  ),
  Block(
    'ViStringBlock',
    ['STRG', 'HLPT'],
    'VI Description and Help Tag',
    'The two text fields of VI Properties » Documentation: `STRG` is the VI description, `HLPT` the '
        "help tag that names the VI's topic in the help file `HLPP` points at. The text is 8-bit in the "
        "saving platform's code page, Windows-1252 in the corpus, never UTF-8; line breaks are CR LF, CR "
        'or LF.',
    [
      Int('length', Word.u32, 'Bytes of text.', access: Access.none),
      Bytes('text', 'The text bytes.', Extent.count('length'), as: 'body'),
      Bytes(
        'slack',
        'Zero bytes that bring the text to a multiple of 32 bytes. Only the `STRG` of an instance file of '
            '`VINS` carries them, 64 of the 386 in the corpus.',
        Extent.rest(),
        zeroFill: ZeroFill(from: 'text', unit: 32),
        access: Access.none,
      ),
    ],
  ),
  Block(
    'ViGcdiRecord',
    ['GCDI'],
    'Generated-Code Debug Info',
    'A record count and a run of records, always in the zlib envelope that `ViSection.bytes` opens; '
        'the layout is the inflated body. Each record starts with a kind byte, and the first is kind 1 in'
        ' every file. Reading kinds 1 and 2 as a u32 and kind 3 as a byte then a u32 tiles the 422 '
        'single-record bodies with the count; the other 570 bodies hold further kinds, 0 and 0xaf among '
        'them, of sizes not decoded. Present in 992 files from LabVIEW 8 to 25.',
    [
      Int('recordCount', Word.u32, 'Number of records; 1 in 422 files, up to 263.'),
      Unknown(
        'records',
        'Records led by a kind byte: 1 and 2 take a u32, 3 a byte and a u32, others TODO.',
        Extent.rest(),
        lead: 1,
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViCoutRecord',
    ['COUT'],
    'COUT Record',
    'Three u32 words carried by seven LabVIEW 2020 files of one project, none of which has an '
        'embedded VI or an owning library: a constant 1, a timestamp, and a third word that is the same '
        'for the five dialog VIs of one directory across a 2020 batch save and a 2021 re-save, and '
        'another for the two error VIs of a second directory saved in 2024. The third word occurs in no '
        'other block of any corpus file, and neither the name of the tag nor its expansion is attested '
        'anywhere public.',
    [
      Int('one', Word.u32, 'Always 1.', access: Access.none),
      Int(
        'timestamp',
        Word.u32,
        'Seconds since 1904-01-01 UTC, the Mac epoch; 2020 to 2024 in the corpus, five files stamped within 44 '
            'seconds of one another.',
      ),
      Unknown(
        'unknown8',
        'One value per directory, kept across re-saves, found nowhere else; role TODO.',
        Extent.length(4),
      ),
    ],
  ),
  Block(
    'ViSectionEntry',
    ['FPSE', 'BDSE'],
    'Front-Panel and Block-Diagram Section Entries',
    'One u32 per heap section, present in every corpus file. It is never zero and matches no size or '
        'count of any block; `FPSE` never exceeds `MUID` but `BDSE` does in 133 files. It names an object'
        ' id of its own heap in a fifth of the files, and the values cluster on a few numbers that many '
        'unrelated files share. Files saved by LabVIEW 8.0 to 8.5 add a second word. Role TODO.',
    [
      Int(
        'value',
        Word.u32,
        "Never zero; an object id of this section's heap in a fifth of the corpus; role TODO.",
      ),
      Int(
        'extra',
        Word.u32,
        'The LabVIEW 8.0 to 8.5 word: zero in 31 of the 49 files that carry it; null otherwise.',
        optional: true,
      ),
    ],
  ),
  Block(
    'ViPiccRecord',
    ['PICC'],
    'Kind and Rectangle Records',
    'One section per record, up to 28 in a VI: a kind word, a flag word and four i16 coordinates. '
        'Kind 3 comes with horizontal spans two or four pixels wide, kind 12 with vertical ones, and '
        'kinds 146 and 2 with free rectangles, not always normalised. The coordinates fall inside a label'
        " or chrome object of the front panel or block diagram in half the records and match no object's "
        'bounds. What the records place is TODO.',
    [
      Int('kind', Word.u16, '146, 3, 12, 2, 1 or 0 in the corpus.'),
      Int('flags', Word.u16, '2306 with kind 146, 1 with kinds 3 and 12, 257 with kind 2; role TODO.'),
      Int('top', Word.i16, ''),
      Int('left', Word.i16, ''),
      Int('bottom', Word.i16, 'Below [top] in most records, above it in some.'),
      Int('right', Word.i16, 'Right of [left] in most records, left of it in some.'),
    ],
  ),
  Block(
    'ViHistory',
    ['HIST'],
    'Revision History',
    "The VI's revision number and history settings in a fixed 40-byte record; every corpus file has "
        'one. Words 4 to 6 and 9 are zero except in 175 files, where they hold a rectangle about 390 by '
        "280 pixels and two small counts, the natural reading being the History window's bounds.",
    [
      Int('formatVersion', Word.u32, 'Always 2.'),
      Int(
        'flags',
        Word.u32,
        'History settings: bit 10 is set in all but 5 files, bit 8 in 34, bits 2 and 5 once each; roles TODO.',
      ),
      Int('revisionNumber', Word.u32, 'The revision number the History window shows, 1 to 2597 in the corpus.'),
      Int('reserved12', Word.u32, 'Zero.'),
      Unknown('unknown16', 'Zero, or 3, 4 or 5 when the rectangle is set; role TODO.', Extent.length(4)),
      Int('top', Word.i16, _historyBounds),
      Int('left', Word.i16, _historyBounds),
      Int('bottom', Word.i16, _historyBounds),
      Int('right', Word.i16, _historyBounds),
      Words('reserved28', Word.u32, 'Zero.', Extent.length(2)),
      Unknown('unknown36', 'Zero, or 2 to 14 when the rectangle is set; role TODO.', Extent.length(4)),
    ],
  ),
  Block(
    'ViIdTable',
    ['NUID'],
    'New UID Table',
    'A counted u32 run about block-diagram objects: a list of object ids led by a zero. The first id '
        'is a wire and the rest are diagram objects of many classes, unsorted, about 6% of the diagram.',
    [
      Int('count', Word.u32, 'Number of ids.'),
      Words(
        'ids',
        Word.u32,
        'Object ids; the first is always zero and the second a wire.',
        Extent.count('count'),
        indexed: true,
      ),
    ],
  ),
  Block(
    'ViUidValueTable',
    ['SUID', 'BNID'],
    'Saved and Block-Name UID Tables',
    "Counted u32 runs about block-diagram objects: lists of (uid, value) pairs led by (0, 0). `SUID`'s "
        'uids are terminal objects (kinds 0x15 and 0x16) and every terminal of one wire or node carries '
        "the same value; `BNID`'s uids are wires sitting directly in a frame and its values are distinct "
        'within a table. The values are small integers whose role is TODO. `SUID` and `BNID` always '
        'travel together.',
    [
      Int('count', Word.u32, 'Number of words, twice the number of pairs.'),
      Words(
        'words',
        Word.u32,
        '(uid, value) pairs; the first pair is (0, 0).',
        Extent.count('count'),
        stride: 2,
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViAlignTable',
    ['BFAL'],
    'Align Table',
    'A counted run of 9-byte entries pairing a rising heap offset with a value and a kind byte. The '
        "name reads the tag letters as \"BF align\"; nothing external attests it, and the entries' roles "
        'are not decoded.',
    [
      Int('count', Word.u32, 'Number of entries.'),
      Records(
        'entries',
        Rec('ViAlignEntry', 'One entry of a [ViAlignTable]; the names are working guesses.', [
          Unknown(
            'unknown0',
            "offset? Always rises and always <= BD's inflated heap size.",
            Extent.length(4),
            access: Access.read,
          ),
          Unknown('unknown4', 'value? A u32, never zero.', Extent.length(4), access: Access.read),
          Unknown(
            'unknown8',
            'kind? Odd in 96% of entries, so possibly a bitmap.',
            Extent.length(1),
            access: Access.read,
          ),
        ]),
        'Entries of 9 bytes.',
        Extent.count('count'),
        indexed: true,
      ),
    ],
  ),
  Block(
    'ViPrintRecord',
    ['PRT '],
    'Print Settings',
    'The page setup the VI was last printed or saved with, a little-endian record of 128 bytes (one '
        'or two more words in 103 LabVIEW 2012 files): the printable area in printer pixels and in '
        "points, the printer's pixels per point, and the four margins in inches, which with the printable"
        ' area add up to Letter in 2074 files and A4 in about 1100. The remaining words are mostly zero; '
        'roles TODO.',
    [
      Int('zero0', Word.u32, 'Zero.', little: true, access: Access.none),
      Int('one4', Word.u32, 'Always 1.', little: true, access: Access.none),
      Unknown('unknown8', 'Two words, zero in all but 37 files; roles TODO.', Extent.length(8)),
      Int('zero16', Word.u32, 'Zero.', little: true, access: Access.none),
      Int('printableHeightPixels', Word.u16, _printablePixels, little: true),
      Int('printableWidthPixels', Word.u16, _printablePixels, little: true),
      Int('zero24', Word.u32, 'Zero.', little: true, access: Access.none),
      Int('printableHeightPoints', Word.u16, _printablePoints, little: true),
      Int('printableWidthPoints', Word.u16, _printablePoints, little: true),
      Float(
        'pixelsPerPoint',
        'Printer pixels per point: 8.333 for 600 dpi, 4.167 for 300, 1.0 for 72.',
        little: true,
      ),
      Unknown('unknown36', '00 4e 00 08 in 2111 files, 00 4e 00 09 in 667; role TODO.', Extent.length(4)),
      Unknown('unknown40', 'A big-endian 2, 8 or 16, then 0 or 1; roles TODO.', Extent.length(8)),
      Unknown('zero48', 'Zero.', Extent.length(28)),
      Unknown('unknown76', 'Zero, or the f32s 2.0, 1.0, 1.0, 1.0 in 11 files; roles TODO.', Extent.length(16)),
      Float('marginTop', _margins, little: true),
      Float('marginLeft', _margins, little: true),
      Float('marginBottom', _margins, little: true),
      Float('marginRight', _margins, little: true),
      Unknown('unknown108', 'Zero in all but one file.', Extent.length(4)),
      Int(
        'printableHeightPointsAgain',
        Word.u16,
        'Repeats the height at 28 in all but one file.',
        little: true,
        access: Access.none,
      ),
      Int(
        'printableWidthPointsAgain',
        Word.u16,
        'Repeats the width at 30 in all but one file.',
        little: true,
        access: Access.none,
      ),
      Float('half116', '0.5 in every file.', little: true, access: Access.none),
      Unknown('zero120', 'Zero.', Extent.length(8)),
      Words(
        'extra',
        Word.u32,
        'One or two words in 103 LabVIEW 2012 files; roles TODO.',
        Extent.rest(),
        optional: true,
      ),
    ],
  ),
  Block(
    'ViGcprRecord',
    ['GCPR'],
    'Generated-Code Properties',
    'A fixed record that carries almost nothing: 13 zero bytes in all 3835 files that have it '
        '(LabVIEW 11 and later).',
    [Unknown('gcprBody', 'Zero in every file; roles TODO.', Extent.length(13), as: 'body', access: Access.read)],
  ),
  Block(
    'ViVpdpRecord',
    ['VPDP'],
    'VI Property Data',
    'A 4-byte word, present in every file from LabVIEW 14 on, zero in all but 15 web-snippet PNGs '
        'where it is 1.',
    [
      Unknown(
        'vpdpWord',
        'Zero, or 1 in 15 snippet PNGs; role TODO.',
        Extent.length(4),
        as: 'word',
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViOffsetTable',
    ['IPSR'],
    'Code Offset Table',
    "A strictly rising run of byte offsets into the VI's compiled code: every one of 12875 offsets in"
        ' 686 files lies below the `VICD` code size but one, and every file that has the table has '
        '`VICD`. Saved by LabVIEW 9 to 13 only. The tag letters suggest an instruction-pointer source '
        'record; what each offset marks is not decoded.',
    [
      Words(
        'offsets',
        Word.u32,
        'Rising byte offsets below the VICD code size; targets TODO.',
        Extent.rest(),
        rising: true,
        indexed: true,
      ),
    ],
  ),
  Block(
    'ViNodeUidSet',
    ['CNST', 'LPIN'],
    'Constant-Node and Loop-Invariant-Node UID Sets',
    'These are both lists of object IDs. They are likely used to perform constant folding, or '
        'optimize loop runs.\n'
        '  - `CNST` contains the list of constant nodes, wires, or nodes only fed by constant nodes.\n'
        '  - `LPIN` contains the list of nodes/wires inside loops that never change value between iterations.\n\n'
        'The exception to both of these are cases and sequences. Objects in those structures are exempted'
        ' from `CNST` and `LPIN` presumably because a frame/case may never run.',
    [
      Words('ids', Word.u32, 'Block-diagram object ids, rising.', Extent.rest(), rising: true, indexed: true),
    ],
  ),
  Block(
    'ViPasswordRecord',
    ['BDPW'],
    'Block-Diagram Password',
    'The MD5 digest of the block-diagram password and two additional unknown digests. Can be 2 or 3 '
        'digests (32/48) bytes.',
    [
      Bytes('passwordDigest', 'MD5 of the password, MD5("") when unprotected.', Extent.length(16)),
      Bytes('digest2', 'Derived digest; derivation TODO.', Extent.length(16)),
      Bytes(
        'digest3',
        'Derived digest; derivation TODO; null in the 32-byte form.',
        Extent.length(16),
        optional: true,
      ),
    ],
  ),
  Block(
    'ViConnectorPaneMap',
    ['CPMp'],
    'Connector Pane Map',
    'Which front-panel data item each connector-pane terminal is wired to.\n\n'
        "TODO: It's worth pointing this to our code that does pane terminal ordering once we have it. "
        '`terminals` follows pane order (see: https://labviewwiki.org/wiki/Connector_pane). `0xFFFF` '
        'means that terminal is unwired. Files saved without this block (4,244 of 7,470) bind each '
        "terminal through the control's own `conNum` attribute instead; `connectorPaneTerminals` reads "
        'both.\n\n'
        "`count` equals `ViFunctionType.parameterCount` of the pane's type (`CONP`) in every one of the "
        "4127 files that have both, so terminal `i` pairs with parameter `i`. A wired terminal's word is "
        "a 0-based index into the panel's data-item cluster, `ViFrontPanelTypes.panelItemsIn` from `FPTD`:"
        ' `items.memberIndexAt(word)` is the descriptor of the control or indicator the terminal is wired'
        ' to, the same descriptor as the parameter in 17954 of 18076 wired terminals and one sharing its '
        "label in the other 6. The 116 remaining words, always the first terminal's, are stored "
        'big-endian (`00 01` where every other word is `01 00`); read as written they index nothing, read'
        ' swapped they obey the law. Which saves do that is TODO. The cluster lists every data item, '
        'wired or not, in tabbing order; the panel heap stores the same top-level controls last-first, '
        'which is why their reversed heap order agrees with the cluster in 4086 of 4106 panels and '
        'differs in dialogs with tab controls or several panes.',
    [
      Int('count', Word.u16, 'Number of pane terminals.', little: true, as: 'length'),
      Words(
        'terminals',
        Word.u16,
        '0-based member of the FPTD data-item cluster, 0xFFFF when unwired.',
        Extent.count('count'),
        little: true,
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViLibraryNames',
    ['LIBN'],
    'Library Names',
    'The names of the libraries owning the VI, outermost first: one `.lvlib`, `.lvclass` or `.xnode`,'
        ' or a library followed by the class it contains. Stored once '
        'per VI; `readOwningLibraryNames` collects them from a whole VI. Files outside any library have '
        'no `LIBN`.',
    [
      Int('count', Word.u32, 'Number of names, outermost library first.', access: Access.none),
      PStrs(
        'names',
        'Library names such as `Caraya.lvlib`, a class after its library.',
        Extent.count('count'),
        indexed: true,
      ),
    ],
  ),
  Block(
    'ViPolymorphicNames',
    ['CPST', 'CPSP'],
    'Polymorphic Instance Menu and Selector Names',
    'A polymorphic VI (`ViKind.polymorphic`) is a collection of VI instances with the same connector '
        'pane pattern: https://www.ni.com/docs/en-US/bundle/labview/page/polymorphic-vis.html\n'
        'The chosen VI can depend on the wire type when `ViOptionFlag.allowPolymorphicTypeAdapt` is set '
        'otherwise it is chosen by the user using a dropdown selector.\n\n'
        'The file keeps the instances in three places that are not redundant:\n\n'
        "  - `LIvi`: one `VIVI` link per instance, naming the instance VI's file and path, in link\n"
        '    order.\n'
        '  - `BDHb`: The polymorphic VI has no real diagram. Its heap holds one sub-VI node per\n'
        '    instance, all at the same position, under one frame whose child references list the\n'
        '    instances in menu order.\n'
        '  - `CPST` and `CPSP`: One caption per instance, in that menu order, the two columns of the\n'
        "    Edit Polymorphic VI dialog. Both are optional, since an instance's file name can stand-in.\n\n"
        "`CPST` is the Menu Name: the entry in the node's right-click Select Type menu, where `:` nests "
        'submenus, so `Compare:Equal:Value` reads Select Type > Compare > Equal > Value. `CPSP` is the '
        'Selector Name: the text drawn in the polymorphic VI selector, the ring under the node shown when'
        ' `ViOptionFlag.showPolymorphicSelector` is set or the user shows it, so the same instance reads '
        '`Equal (Value)` there.\n\n'
        'The LabVIEW 7.0 file of the corpus carries 22 `CPST` sections that list ring items such as `OFF` '
        'and `ON`; in two of them more bytes follow the counted strings, which this layout does not cover. '
        'TODO.',
    [
      Int('count', Word.u32, '', access: Access.none),
      PStrs(
        'strings',
        'One name per instance.',
        Extent.count('count'),
        indexed: true,
        as: 'names',
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViConditionalSymbols',
    ['CCST'],
    'Conditional-Compilation Symbols',
    'The conditional-compilation symbols a VI was saved against, each name paired with its value: '
        "LabVIEW's own `TARGET_TYPE`, `TARGET_BITNESS`, `RUN_TIME_ENGINE` and `OS`, or ones a project "
        'defines. All the names come first, then the values in the same order; the table is usually '
        'empty.',
    [
      Int('count', Word.u32, 'Number of symbols.'),
      Records(
        'names',
        _ccstString,
        'The symbol names.',
        Extent.count('count'),
        as: 'nameStrings',
        access: Access.read,
      ),
      Records(
        'values',
        _ccstString,
        'The values, after every name, in name order.',
        Extent.count('count'),
        as: 'valueStrings',
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViTextRecord',
    ['TRec'],
    'Text Record',
    'One record per piece of text on the panel or diagram of a VI saved by LabVIEW 7.1 to 8.5, stored'
        ' as many `TRec` sections per file (2988 in the 35 corpus files, up to 114 in one) that the heap '
        "refers to by section index: the text's bounds, a background colour and the text itself, which is"
        ' a control or pane label or a node name (`Pane`, `error out`, `status`, `Merge Errors.vi`). 1335'
        ' sections carry no run. Later versions keep text in the heap instead.',
    [
      Unknown('unknown0', '0 in 1786 sections, else 0x200, 0x600, 0x8600 or 0x400; role TODO.', Extent.length(4)),
      Unknown('unknown4', 'A zero u16, then 0x4404, 0x0404, 0x0402 or a relative; roles TODO.', Extent.length(4)),
      Int('zero8', Word.u32, 'Zero.', access: Access.none),
      Int('top', Word.i16, _textBounds),
      Int('left', Word.i16, _textBounds),
      Int('bottom', Word.i16, _textBounds),
      Int('right', Word.i16, _textBounds),
      Unknown('unknown20', 'The bounds again as four i32, left one greater; role TODO.', Extent.length(16)),
      Int('zero36', Word.u32, 'Zero.', access: Access.none),
      Int(
        'backgroundColor',
        Word.u32,
        '0x01000000 (transparent) in 1411 sections, white in 944, greys otherwise.',
      ),
      Unknown('unknown44', 'Zero in 2496 sections, else small values at 48, 64, 68; TODO.', Extent.length(28)),
      Records(
        'runs',
        Rec('TrecRun', 'One text run.', [
          Int('runLength', Word.u32, '', access: Access.none),
          Bytes('text', '', Extent.count('runLength')),
        ]),
        'Runs to the end of the payload.',
        Extent.rest(),
        indexed: true,
      ),
    ],
  ),
  Block(
    'ViBookmarkList',
    ['BKMK'],
    'Bookmarks',
    'Two counted tables of text entries, the first with an extra word per entry; their roles are not '
        'decoded.',
    [
      Int('countA', Word.u32, 'Entries in table A.', access: Access.none),
      Records(
        'tableA',
        Rec('ViBookmarkEntryA', 'One entry of table A.', [
          Int('wordA', Word.u32, 'Role TODO.'),
          Int('wordB', Word.u32, 'Role TODO.'),
          Int('textLength', Word.u32, '', access: Access.none),
          Bytes('text', '', Extent.count('textLength')),
        ]),
        '',
        Extent.count('countA'),
        access: Access.read,
      ),
      Int('countB', Word.u32, 'Entries in table B, after table A.', access: Access.none),
      Records(
        'tableB',
        Rec('ViBookmarkEntryB', 'One entry of table B.', [
          Int('wordB', Word.u32, 'Role TODO.'),
          Int('textLength', Word.u32, '', access: Access.none),
          Bytes('text', '', Extent.count('textLength')),
        ]),
        '',
        Extent.count('countB'),
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViVersBlock',
    ['vers'],
    'Version Record',
    'The Mac `vers` resource layout: the numeric version of the saving LabVIEW, a region code, then '
        'the short and long version strings; the short string spells the numeric version and the long one'
        ' is empty in all but one of the 28191 corpus sections. A VI with compiled code carries five sections: the first, third and fifth give the '
        'saving version with its build number, the second and fourth the base release with patch and '
        'build cleared, which `LVSR` repeats. A VI whose compiled code is kept separately carries only '
        'the first, and `LVSR` then repeats it with patch and build cleared.',
    [
      VersionWord(
        'versionWord',
        'BCD major byte, then minor in the high nibble and patch in the low, then the stage and build bytes, see '
            '[ViVersionWord].',
      ),
      Int(
        'regionCode',
        Word.u16,
        'The Mac region code: zero for nearly every save, 14 and 1 in localized ones.',
      ),
      PStr('versionText', 'Short version string.'),
      PStr(
        'infoText',
        'Long version string, after versionText; empty in the corpus but for one section of the LabVIEW 7.0 file, '
            '`Oldest compatible LabVIEW.`.',
      ),
    ],
  ),
  Block(
    'ViSaveRecord',
    ['LVSR'],
    'LabVIEW Save Record',
    "General information about a saved VI file: the saving version, the VI's kind, its settings and saved status "
        'as bit sets, and a few digests. The record grows with the saving version (96 bytes in LabVIEW 7.1, 120 by '
        '8.6, 136 by 10, 137 by 14, 144 by 15, 160 after), so every field past 96 is optional. The bit names follow '
        "pylabview's reading of the record; the corpus attests the ones the bit-set docs mark. It contradicts two of "
        "pylabview's claims: the digest at 96 is `MD5(\"\")` in every file including the five whose block diagram is "
        'password-protected, so it is not the block-diagram password (`BDPW` holds that), and the priority word '
        'takes the value 5 in the 179 files whose subroutine bit is set and in no other.',
    [
      VersionWord(
        'versionWord',
        'Saving LabVIEW version; its major and minor are those of the first `vers` in 8808 of 9181 files.',
      ),
      Int('statusFlags', Word.u32, 'Bit set named by [ViStatusFlag].', flags: 'ViStatusFlag'),
      Int('optionFlags', Word.u32, 'Bit set named by [ViOptionFlag].', flags: 'ViOptionFlag'),
      Int('flags12', Word.u32, 'Bit 2 is `autoHandlesMenus`; the others are clear in all but two files.'),
      Int('unknown16', Word.u16, '3, or 1 in 35 files; role TODO.', access: Access.none),
      Int('windowFlags', Word.u16, 'Bit set named by [ViWindowFlag].', flags: 'ViWindowFlag'),
      Int(
        'hiddenButtons',
        Word.u16,
        'Bit set named by [ViToolbarButton]: the toolbar buttons hidden while the VI runs.',
        flags: 'ViToolbarButton',
      ),
      Int('frontPanelFlags', Word.u16, 'Bit set named by [ViFrontPanelFlag].', flags: 'ViFrontPanelFlag'),
      Int('stateFlags', Word.u32, 'Bit set named by [ViStateFlag].', flags: 'ViStateFlag'),
      Int('unknown28', Word.u32, '0 to 5, 1 in all but 586 files; role TODO.', access: Access.none),
      Int('priority', Word.u16, 'The priority the VI runs at.', of: 'ViPriority'),
      Int('viType', Word.u16, 'The kind of VI the file holds.', of: 'ViKind', as: 'kind'),
      Int('executionSystem', Word.i32, 'The execution system the VI prefers.', of: 'ViExecutionSystem'),
      Unknown(
        'unknown40',
        'Zero in all but 5 files, where two four-character codes repeat and a 2 or 3 follows; roles TODO.',
        Extent.length(12),
      ),
      Unknown('unknown52', 'Digest-like: distinct in 8048 of 8316 files; role TODO.', Extent.length(16)),
      Int('frontPanelGrid', Word.u32, 'Front-panel alignment grid in pixels, 12 by default.'),
      Int('blockDiagramGrid', Word.u32, 'Block-diagram alignment grid in pixels, 16 by default.'),
      Int('unknown76', Word.u16, 'Zero in all but 53 files; role TODO.', access: Access.none),
      Int('controlStyle', Word.u16, 'The palette style new controls and indicators take.', of: 'ViControlStyle'),
      Unknown(
        'unknown80',
        'Digest-like: distinct in 8048 of 8316 files, equal to `unknown52` in 12; role TODO.',
        Extent.length(16),
      ),
      Unknown('unknown96', '`MD5("")` in every corpus file; role TODO.', Extent.length(16), optional: true),
      Int('unknown112', Word.u32, '0x1000, 0 or 0x4000; role TODO.', access: Access.none, optional: true),
      Int(
        'unknown116',
        Word.i32,
        'Zero in all but 16 files, where it is -2 to 2; role TODO.',
        access: Access.none,
        optional: true,
      ),
      Unknown(
        'unknown120',
        'Digest-like: distinct in 7831 of 8065 files, zero in 207; role TODO.',
        Extent.length(16),
        optional: true,
      ),
      Int('unknown136', Word.u8, '0, 1 or 2; role TODO.', access: Access.none, optional: true),
      Unknown('unknown137', 'Zero.', Extent.length(3), optional: true),
      Int('unknown140', Word.u32, '0xFFFFFFFF, or 0 in 403 files; role TODO.', access: Access.none, optional: true),
      Unknown(
        'unknown144',
        '`MD5("")` in 5037 of 6158 files, zero in 409, 527 distinct values; role TODO.',
        Extent.length(16),
        optional: true,
      ),
    ],
  ),
  Block(
    'ViTagStore',
    ['VITS'],
    'VI Tag Store',
    "The VI's persistent tags: (name, variant) pairs that VI Server's `Set Tag` attaches to the VI and that "
        "LabVIEW's own tools use for their bookkeeping; the corpus holds 20 names, led by `NI.LV.All.SourceOnly`, "
        '`NI_IconEditor`, `_ni_LastKnownOwningLVClassCluster`, `NI.LV.ALL.VILastSavedTarget`, '
        '`NI.LV.ALL.goodSyntaxTargets`, `Localized` and `_OriginalInstancePath`. Names are free strings, so no '
        'closed set exists; `BDTS` holds the tags of diagram objects the same way. How a value is framed follows '
        'the version of the file, in a library that of the member: files saved by LabVIEW 15 and later prefix each '
        'value with its byte length (16051 entries of the corpus); LabVIEW 8.5 through 14 store the variant bare '
        '(3456 entries), so its extent comes from walking it; the LabVIEW 7 files prefix a length that counts its '
        'own four bytes and store the variant without a version word or type count (2 entries). No corpus file '
        'saved between LabVIEW 7.1 and 8.5 carries a tag, so the version at which the bare form starts is taken to '
        'be 8.0 and is not attested. A flattened variant is `[u32 version][u32 typeCount][typeCount type '
        'descriptors][u2p2 hasValue][u2p2 typeIndex][value][u32 attributeCount][attributes]`, an attribute being a '
        'length-prefixed name and another flattened variant; it carries its descriptors at every version, where a '
        'variant of the data space names a type of `VCTP` from LabVIEW 8.6.',
    [
      Int('count', Word.u32, 'Number of tags.', as: 'declaredCount'),
      Records('entries', _tagEntry, 'The tags.', Extent.count('count'), access: Access.read),
    ],
  ),
  Block(
    'ViDiagramTagStore',
    ['BDTS'],
    'Block-Diagram Tag Store',
    'The persistent tags of block-diagram objects.\n\n'
        "A tag is a (name, variant) pair that VI Server's `Set Tag` method attaches to any object and `Get Tag` "
        'reads back. A tag set with `Is Persistent?` true is saved with the VI, in `VITS` when it belongs to the '
        'VI and here when it belongs to a diagram object.\n\n'
        'Names are free strings chosen by whoever sets them, so no closed set exists. The corpus has one tag, '
        '`SIM Discrete Run`, on a simulation node.\n\n'
        '34 files carry the block, 23 of them naming no object; the others name 14 objects, 13 of which have no '
        'tags left. Entries are framed as in `VITS`.',
    [
      Int('count', Word.u32, 'Number of tagged objects.', as: 'declaredCount'),
      Records(
        'objects',
        Rec('ViDiagramTagObject', 'One tagged object.', [
          Int('oid', Word.u32, 'Object id.'),
          Int('tagCount', Word.u32, 'Tags that follow.', access: Access.none),
          Records(
            'tags',
            _tagEntry,
            "The object's tags, as `VITS` entries.",
            Extent.count('tagCount'),
            access: Access.read,
          ),
        ]),
        'The tagged objects.',
        Extent.count('count'),
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViFontTable',
    ['FTAB'],
    'Font Table',
    "The fonts the heaps' text runs refer to by id: a platform word, the three predefined-font slots that lead "
        'every table, one 16-byte metric record per font, then the packed Pascal names, one per record whose '
        '`nameOffset` is not zero, each lying where its record says. Heap text runs address fonts by `fontId + 3`, '
        'past the three leading slots, in every one of 171822 corpus runs. A one-character name `0`, `1` or `2` '
        'refers back to one of those slots instead of naming a face: 17684 of the 47322 names of the corpus do. '
        'Five records are sixteen zero bytes and have no name.',
    [
      Int('version', Word.u16, 'Always 1.'),
      Int(
        'platform',
        Word.u16,
        '2 in 9099 files, 4 in 77, 3 in 3 and 1 in 2: the saving platform, 1 with Lucida Grande, 2 with Windows '
            'faces, 4 with System Font Regular.',
      ),
      Int('predefinedSlots', Word.u16, 'Always 3: the predefined slots that lead the table.'),
      Int('fontCount', Word.u16, 'Number of fonts, 4 to 21, the first three being the predefined slots.'),
      Records(
        'records',
        Rec('ViFontEntry', 'One font record of a [ViFontTable].', [
          Int(
            'nameOffset',
            Word.u32,
            'Offset of the name within the payload; zero in a record of sixteen zero bytes, which has no name.',
          ),
          Int(
            'size',
            Word.u16,
            'Point size, 15 in most entries; 0x8000 when unset, which a reference to a predefined slot always is.',
          ),
          Int(
            'flagsByte',
            Word.u8,
            'Bit 0x04 in 55 percent of entries, bit 0x80 in most entries whose size is unset, bit 0x02 in 174; '
                'roles TODO.',
          ),
          Int('styleFlags', Word.u8, 'Style bits: zero in all but 409 entries, which set 1, 2, 4 or 16; roles TODO.'),
          Int('weight', Word.u16, '1000 for bold, 0 otherwise; 0x8000 when unset.'),
          Int('resolvedSize', Word.u16, 'Pixel size the run renders at, 15 for Segoe UI.'),
          Int(
            'metricA',
            Word.u16,
            'Rises with the pixel size and exceeds metricB in all but 33 entries, 217 for Segoe UI at 15 pixels; '
                '32767 in 1341 unresolved entries; role TODO.',
          ),
          Int(
            'metricB',
            Word.u16,
            'Rises with the pixel size, 212 for Segoe UI at 15 pixels; 1 in the unresolved entries; role TODO.',
          ),
        ]),
        'fontCount records of 16 bytes.',
        Extent.count('fontCount'),
        as: 'entries',
        access: Access.read,
      ),
      PStrs(
        'names',
        'Font names, packed, in record order, one per record whose nameOffset is not zero.',
        Extent.located('records', 'nameOffset'),
      ),
    ],
  ),
  Block(
    'ViConnectorPaneIndex',
    ['CONP', 'CPC2'],
    'Connector Pane',
    'The connection points a VI has when used as a sub-VI, as a type. A body of two bytes is the 1-based index of '
        'that type among the `VCTP` top-level types; a longer body is a type pool of its own, '
        '[ViConnectorPaneInline]. What the type is follows the kind of the VI, the `LVSR` word '
        '`ViSaveRecord.kind`:\n'
        '  - `ViKind.standard`: a [ViFunctionType] with one parameter per pane terminal, in pane order. A wired '
        "terminal's parameter is the descriptor of the control or indicator behind it, and its label is that "
        "control's name; an unwired terminal's is a [ViVoidType] with no label.\n"
        '  - `ViKind.global`: a [ViClusterType], presumably of the globals.\n'
        '  - `ViKind.polymorphic`: a [ViPolyViType], a 32-bit id distinct per VI whose derivation is not decoded; '
        'the instances are named by `CPST`.\n'
        '  - `ViKind.control` (one corpus file): a [ViTypedefType] over a cluster.\n\n'
        'TODO: which terminals are inputs and which outputs, and their required, recommended and optional '
        'settings, are not decoded; the function descriptor carries bytes after its parameter list that are the '
        'place to look.\n\n'
        '`CPC2` is a second copy in the same forms. In every file that has both, its type has the same parameters '
        "and parameter types as `CONP`'s (the labels differ in a few files); the two descriptors differ only in "
        "the undecoded bytes after the parameter list, where `CONP`'s first byte is 2 or 3 and `CPC2`'s is 0, and "
        'in a polymorphic VI `CPC2` is the function type where `CONP` is the [ViPolyViType]. TODO: what the second '
        'copy is for.',
    [Int('typeIndex', Word.u16, '1-based index among the VCTP top-level types.')],
    family: 'ViConnectorPane',
    form: BodyLength(2),
  ),
  Block(
    'ViConnectorPaneInline',
    ['CONP', 'CPC2'],
    'Connector Pane Type Pool',
    _ownPool,
    [Types('pool', _pooledTypes, pooledFrom: (8, 6), topLevel: 1)],
    family: 'ViConnectorPane',
  ),
  Block(
    'ViFrontPanelTypeIndex',
    ['FPTD'],
    'Front-Panel Datalog Type',
    "The type a datalog of this VI's panel would use: a datalog refnum whose record is a two-member cluster, the "
        "second member being the cluster of the front panel's data items in the order `CPMp` indexes them "
        '(`panelItemsIn`); the role of the first member is TODO. A body of two bytes is the '
        '1-based index of that refnum type among the `VCTP` top-level types; a longer body whose first word is '
        'its own length is [ViFrontPanelTypeLabview7], and any other is a type pool of its own, '
        '[ViFrontPanelTypeInline].',
    [
      Int(
        'typeIndex',
        Word.u16,
        "1-based index among the VCTP top-level types of the panel's datalog refnum type.",
      ),
    ],
    family: 'ViFrontPanelType',
    form: BodyLength(2),
  ),
  Block(
    'ViFrontPanelTypeLabview7',
    ['FPTD'],
    'Front-Panel Datalog Type of LabVIEW 7',
    'The form of the one LabVIEW 7.0 file of the corpus: its own length, then descriptors in a grammar that is not '
        'decoded.',
    [
      Int('length', Word.u16, 'Equals the payload length.', access: Access.none),
      Unknown('unknown2', 'Type descriptors in the LabVIEW 7 grammar; not decoded.', Extent.rest()),
    ],
    family: 'ViFrontPanelType',
    form: LengthField('length'),
  ),
  Block(
    'ViFrontPanelTypeInline',
    ['FPTD'],
    'Front-Panel Datalog Type Pool',
    _ownPool,
    [Types('pool', _pooledTypes, pooledFrom: (8, 6), topLevel: 1)],
    family: 'ViFrontPanelType',
  ),
  Block(
    'ViIcon8',
    ['icl8'],
    'Icon, 8 Bits per Pixel',
    'The VI icon as a 32×32 bitmap in the Mac icon-resource layout of its tag: one byte, one nibble (`icl4`, '
        '[ViIcon4]) or one bit (`ICON`, [ViIcon1]) per pixel, rows top to bottom, pixels left to right, indices '
        "into the Mac system palette. The shallower bitmaps are LabVIEW's own renderings, not reductions of "
        '`icl8`: `icl4` rarely equals the nearest 16-colour match and `ICON` matches a luminance threshold in '
        'only two of three VIs.',
    [Bytes('pixels', 'Palette index per pixel, 32 rows of 32.', Extent.length(1024))],
    family: 'ViLegacyIcon',
  ),
  Block(
    'ViIcon4',
    ['icl4'],
    'Icon, 4 Bits per Pixel',
    'The 16-colour icon, see [ViIcon8].',
    [Bytes('pixels', 'Palette index per pixel, one nibble each, high nibble first.', Extent.length(512))],
    family: 'ViLegacyIcon',
  ),
  Block(
    'ViIcon1',
    ['ICON'],
    'Icon, 1 Bit per Pixel',
    'The black-and-white icon, see [ViIcon8].',
    [
      Bytes(
        'pixels',
        'One bit per pixel, most significant bit first: 1 = black, 0 = white.',
        Extent.length(128),
      ),
    ],
    family: 'ViLegacyIcon',
  ),
  Block(
    'ViPngStream',
    ['MNGI'],
    'PNG Image',
    'A picture as a bare PNG stream, run to its `IEND` chunk, which ends the body; a body that does not begin '
        'with the PNG signature is an MNG stream, [ViMngStream]. The `IHDR` chunk is 13 bytes in every corpus '
        'stream, and every chunk carries the CRC-32 of its type and data. `images.zig` measures how much of a '
        'stream is accounted for byte by byte.',
    _pngStream,
    family: 'ViChunkStream',
    form: SignatureAt(0, _pngSignature),
  ),
  Block(
    'ViMngStream',
    ['MNGI'],
    'MNG Animation',
    'An animation as a bare MNG stream, run to its `MEND` chunk, which ends the body: an `MHDR` chunk of 28 '
        'bytes in every corpus stream, then chunks that embed the `IHDR` to `IEND` chunks of each frame.',
    [
      Const('signature', [0x8a, 0x4d, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], '8a "MNG" 0d 0a 1a 0a.'),
      Int('headerLength', Word.u32, 'Bytes of `MHDR` data: 28.', equals: 28, access: Access.none),
      Const.text('headerType', 'MHDR', '`MHDR`.'),
      Int('frameWidth', Word.u32, 'Frame width in pixels.'),
      Int('frameHeight', Word.u32, 'Frame height in pixels.'),
      Int('ticksPerSecond', Word.u32, 'Ticks per second.'),
      Int('layerCount', Word.u32, 'Nominal layer count.'),
      Int('frameCount', Word.u32, 'Nominal frame count.'),
      Int('playTime', Word.u32, 'Nominal play time in ticks.'),
      Int('simplicityProfile', Word.u32, 'The simplicity profile bits.'),
      Int('headerCrc', Word.u32, 'CRC-32 of the type and data of `MHDR`.'),
      Records(
        'chunks',
        _pngChunk,
        'The chunks after `MHDR`, to `MEND`.',
        Extent.until('type', 'MEND'),
        access: Access.read,
      ),
    ],
    family: 'ViChunkStream',
  ),
  Block(
    'ViDataSpaceHeaderOnly',
    ['DSIM'],
    'Data-Space Image Header',
    'A 16-byte body carrying only the geometry. No corpus section has this form.',
    [
      Int('zero0', Word.u32, 'Zero.', equals: 0, access: Access.none),
      Int('width', Word.u16, 'Pixels per row.'),
      Int('height', Word.u16, 'Rows.'),
      Int('depth', Word.u16, 'Bits per pixel.'),
      Unknown('unknown10', 'Three u16 words; roles TODO.', Extent.length(6)),
    ],
    family: 'ViDataSpaceImage',
    form: BodyLength(16),
  ),
  Block(
    'ViDataSpacePng',
    ['DSIM'],
    'Data-Space Image',
    'A raster header followed by a PNG stream at 46 ([ViDataSpacePng]), by two bytes and a PNG stream at 48 '
        '([ViDataSpacePaddedPng]) or by the packed pixels ([ViDataSpaceRaster]); a 16-byte body is '
        '[ViDataSpaceHeaderOnly]. The header repeats its geometry, which must agree. The bytes after the stream '
        'or the pixels are retained: 6 or 7 after most streams, none after most rasters; their layout is TODO.',
    [..._dsimGeometry, _dsimPixelBytes, ..._dsimRepeat, ..._pngStream, _dsimTrailer],
    family: 'ViDataSpaceImage',
    form: SignatureAt(46, _pngSignature),
  ),
  Block(
    'ViDataSpacePaddedPng',
    ['DSIM'],
    'Data-Space Image with a Word before its PNG',
    'The form of [ViDataSpacePng] whose stream starts at 48: every corpus section of it is 8 bits deep with a '
        'palette, and the last word of `unknown40` is 0x00FF.',
    [
      ..._dsimGeometry,
      _dsimPixelBytes,
      ..._dsimRepeat,
      Unknown('unknown46', 'A u16: 0, or 0x8000 in four corpus sections; role TODO.', Extent.length(2)),
      ..._pngStream,
      _dsimTrailer,
    ],
    family: 'ViDataSpaceImage',
    form: SignatureAt(48, _pngSignature),
  ),
  Block(
    'ViDataSpaceRaster',
    ['DSIM'],
    'Data-Space Raster',
    'The form of [ViDataSpacePng] whose body is the packed pixels, `depth` bits each: 24 bits in all but eight '
        'corpus sections. The 24-bit raster is the picture a VI stores of itself.',
    [
      ..._dsimGeometry,
      Int(
        'pixelBytes',
        Word.i32,
        'width × height × depth / 8.',
        product: Product(['width', 'height', 'depth'], over: 8),
      ),
      ..._dsimRepeat,
      Bytes('pixels', 'The packed pixels, rows top to bottom.', Extent.count('pixelBytes')),
      _dsimTrailer,
    ],
    family: 'ViDataSpaceImage',
  ),
  Block(
    'ViPath',
    ['HLPP', 'DLLP'],
    'Help and DLL Paths',
    'One `PTH0` path filling the body; `ViPath` in `pth0.dart` reads it and says what its components spell. '
        "`HLPP` is the VI's context-help document: an absolute path from the `<helpdir>` symbolic root, or the "
        'relative path `<Not A Path>` when none is set. `DLLP` is the path of a DLL the VI links; the corpus '
        'holds one, a relative path climbing six directories. The same record lies inside link-info entries and '
        'heap records.',
    [
      Const.text('magic', 'PTH0', '"PTH0".'),
      Int('length', Word.u32, 'Bytes that follow this word.', spansRest: true, access: Access.none),
      Int('pathType', Word.u16, 'The [ViPathType] code.', of: 'ViPathType', as: 'type'),
      Int('componentCount', Word.u16, 'Number of components.'),
      PStrs('components', 'The path components.', Extent.count('componentCount')),
    ],
    handView: 'pth0.dart',
  ),
  Block(
    'ViEmfMetafile',
    ['WEMF'],
    'Windows Enhanced Metafile',
    'A picture as an enhanced metafile, little-endian: a header record, then records to the one of type '
        '[EmfRecordType.eof], which ends the body. Every record starts with its type and its size, which counts '
        'the record from its type word and is a multiple of 4. The header is laid out as the published format '
        'names it; in every corpus section `fileBytes` is the length of the body, `recordCount` the number of '
        'records with the header, and `version` 0x10000. The parameters of the records are not decoded.',
    [
      Const('headerType', [1, 0, 0, 0], '[EmfRecordType.header].'),
      Int('headerSize', Word.u32, 'Bytes of the header record.', little: true, multipleOf: 4),
      Int('boundsLeft', Word.i32, 'Left of the inclusive bounds rectangle, in device units.', little: true),
      Int('boundsTop', Word.i32, 'Top of the bounds rectangle.', little: true),
      Int('boundsRight', Word.i32, 'Right of the bounds rectangle.', little: true),
      Int('boundsBottom', Word.i32, 'Bottom of the bounds rectangle.', little: true),
      Int('frameLeft', Word.i32, 'Left of the frame rectangle, in hundredths of a millimetre.', little: true),
      Int('frameTop', Word.i32, 'Top of the frame rectangle.', little: true),
      Int('frameRight', Word.i32, 'Right of the frame rectangle.', little: true),
      Int('frameBottom', Word.i32, 'Bottom of the frame rectangle.', little: true),
      Const.text('signature', ' EMF', '" EMF".'),
      Int('version', Word.u32, 'The format version, 0x10000.', little: true),
      Int('fileBytes', Word.u32, 'Bytes of the metafile.', little: true),
      Int('recordCount', Word.u32, 'Records in the metafile, the header among them.', little: true),
      Int('handleCount', Word.u16, 'Graphics objects the records create, and one.', little: true),
      Int('reserved', Word.u16, 'Zero.', little: true, equals: 0, access: Access.none),
      Int('descriptionLength', Word.u32, 'UTF-16 units of the description, 0 without one.', little: true),
      Int('descriptionOffset', Word.u32, 'Where in the header the description starts, 0 without one.', little: true),
      Int('paletteEntries', Word.u32, 'Entries of the palette the last record carries.', little: true),
      Int('deviceWidth', Word.u32, 'Width of the reference device in pixels.', little: true),
      Int('deviceHeight', Word.u32, 'Height of the reference device in pixels.', little: true),
      Int('deviceWidthMm', Word.u32, 'Width of the reference device in millimetres.', little: true),
      Int('deviceHeightMm', Word.u32, 'Height of the reference device in millimetres.', little: true),
      Unknown(
        'headerRest',
        'The rest of the header record: 20 bytes in every corpus section, then the description; layout TODO.',
        Extent.sized('headerSize'),
        access: Access.read,
      ),
      Records(
        'records',
        _emfRecord,
        'The records after the header, to the one of type [EmfRecordType.eof].',
        Extent.untilMember('type', 'EmfRecordType.eof'),
        access: Access.read,
      ),
    ],
  ),
  Block(
    'ViInstanceFile',
    ['VINS'],
    'VI Instance',
    'One instance VI of an Express VI of the caller: a whole VI file, parsed like the VI that embeds it, with '
        'its own diagram, panel and compiled code, and in two corpus files instances of its own. A section that does not begin with the `RSRC` signature is '
        'the directory, [ViInstanceDirectory]. In every corpus block the directory is the first section and '
        'the instances follow in directory order; a parse pairs them in the `instance` table.',
    [
      Const.text('signature', 'RSRC', '"RSRC", the first bytes of the file.'),
      Bytes('rest', 'The file after its signature.', Extent.rest(), access: Access.none),
    ],
    family: 'ViInstances',
    form: SignatureAt(0, [0x52, 0x53, 0x52, 0x43]),
  ),
  Block(
    'ViInstanceDirectory',
    ['VINS'],
    'VI Instance Directory',
    'The names of the instances the later sections of the block hold: a count, then one 256-byte slot per '
        'instance.',
    [
      Int('count', Word.u32, 'Number of instances.'),
      Records('slots', _instanceSlot, 'One slot per instance, in section order.', Extent.count('count'), indexed: true),
    ],
    family: 'ViInstances',
  ),
  Block(
    'ViCompiledCode',
    ['VICD'],
    'VI Compiled Code',
    'Compiled machine code for one target architecture: this header, the fixups and the code, and a `CODE` '
        'chunk that may carry a symbol table. The chunk is not at a fixed place: `compiled_code.zig` locates it '
        'and a parse gives the section a row of `compiled_code`. Bit 0x100 of `layoutWord` puts the pointer to '
        'the chunk at 36, clear at 28, and a 64-bit architecture 4 bytes later in both. The chunk is bare '
        '([CodeChunkBare32], [CodeChunkBare64]) when it ends the body at its own size, else the head of a symbol table '
        '([CodeTableHead32], [CodeTableHead64]) and `count` names, each a u32le length and its characters padded to 4 '
        'bytes. Every chunk states its own offset. The section usually stores the payload in the zlib envelope '
        'that `ViSection.bytes` opens, and plain in one corpus file. `codeStart` plus `codeSize` runs past the '
        'chunk in 6335 of 8936 corpus sections, so the two do not locate the code within this body; their '
        'roles are TODO.',
    [
      Int('codeStart', Word.u32, 'An offset; role TODO.', little: true),
      Int('architecture', Word.u32, 'The target, a [CodeArchitecture] tag.', as: 'architectureWord'),
      Int('codeSize', Word.u32, 'A size; role TODO.', little: true),
      Int('layoutWord', Word.u32, 'Bit 0x100 selects where the pointer to the chunk lies.', little: true),
      Int('flags', Word.u32, 'Bits TODO.', little: true),
      Const.text('codeTag', 'code', '"code".'),
      Bytes(
        'located',
        'The fixups, the machine code and the `CODE` chunk. The row of `compiled_code` says where the chunk '
            'starts; the bytes before it are not decoded but for the pointer to it.',
        Extent.rest(),
        access: Access.none,
      ),
    ],
    handView: 'blocks/VICD_compiled_code.dart',
  ),
];

const _instanceSlot = Rec('ViInstanceSlot', 'The slot of one instance.', [
  PStr('name', 'The file name of the instance, zero to the end of the slot.', slot: 256),
]);
const _emfRecord = Rec('EmfRecord', 'One metafile record.', [
  Int('type', Word.u32, 'The record type, an [EmfRecordType] code.', little: true),
  Int('size', Word.u32, 'Bytes of the record from its type word.', little: true, multipleOf: 4),
  Bytes('parameters', 'The parameters of the record; not decoded.', Extent.sized('size')),
]);
const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
const _pngChunk = Rec('PngChunk', 'One PNG or MNG chunk.', [
  Int('length', Word.u32, 'Bytes of data.'),
  Int('type', Word.u32, 'The chunk type, four characters.'),
  Bytes('data', 'The data.', Extent.count('length')),
  Int('crc', Word.u32, 'CRC-32 of the type and the data.'),
]);
const _pngStream = <Fld>[
  Const('signature', _pngSignature, '89 "PNG" 0d 0a 1a 0a.'),
  Int('headerLength', Word.u32, 'Bytes of `IHDR` data: 13.', equals: 13, access: Access.none),
  Const.text('headerType', 'IHDR', '`IHDR`.'),
  Int('imageWidth', Word.u32, 'Image width in pixels.'),
  Int('imageHeight', Word.u32, 'Image height in pixels.'),
  Int('bitDepth', Word.u8, 'Bits per sample or per palette index.'),
  Int('colourType', Word.u8, '0 greyscale, 2 truecolour, 3 indexed, 4 greyscale with alpha, 6 truecolour with alpha.'),
  Int('compression', Word.u8, 'Compression method: 0, deflate.'),
  Int('filter', Word.u8, 'Filter method: 0.'),
  Int('interlace', Word.u8, '0 for none, 1 for Adam7.'),
  Int('headerCrc', Word.u32, 'CRC-32 of the type and data of `IHDR`.'),
  Records(
    'chunks',
    _pngChunk,
    'The chunks after `IHDR`, to `IEND`.',
    Extent.until('type', 'IEND'),
    access: Access.read,
  ),
];
const _dsimGeometry = <Fld>[
  Int('zero0', Word.u32, 'Zero.', equals: 0, access: Access.none),
  Int('width', Word.u16, 'Pixels per row.'),
  Int('height', Word.u16, 'Rows.'),
  Int('depth', Word.u16, 'Bits per pixel: 8, 24 or 32.'),
  Unknown('unknown10', 'Three u32 words; roles TODO.', Extent.length(12)),
];
const _dsimPixelBytes = Int('pixelBytes', Word.i32, 'Negative before a PNG stream; role TODO.');
const _dsimRepeat = <Fld>[
  Int('zero26', Word.u32, 'Zero.', equals: 0, access: Access.none),
  Int('width2', Word.u16, 'Repeats width.', repeats: 'width', access: Access.none),
  Int('height2', Word.u16, 'Repeats height.', repeats: 'height', access: Access.none),
  Int('depth2', Word.u16, 'Repeats depth.', repeats: 'depth', access: Access.none),
  Int('zero36', Word.u32, 'Zero.', equals: 0, access: Access.none),
  Unknown('unknown40', 'Three u16 words: 0x00FF, 0xFFFF, then 0 or 0x00FF; roles TODO.', Extent.length(6)),
];
const _dsimTrailer = Unknown(
  'trailer',
  'The bytes after the stream or the pixels, retained; layout TODO.',
  Extent.rest(),
  access: Access.read,
);

const _ownPool =
    'A type pool of its own, with one top-level type. The descriptors are in the grammar of `VCTP` when the '
    'version of the file is LabVIEW 8.6 or later and in the inline grammar before; in a library the version is '
    'that of the member, the `UCRF` section with the same section id. A body with no version to go by is not '
    'decoded.';
const _pooledTypes = 'A type pool in the VCTP grammar, or the inline grammar before LabVIEW 8.6.';
const _historyBounds =
    'The rectangle words 5 and 6 hold, as top, left, bottom and right; all zero in all but 175 files.';
const _printablePixels = 'Printable height and width in printer pixels, 6392 by 4892 for Letter at 600 dpi.';
const _printablePoints = 'Printable height and width in points, 767 by 587 for Letter with 0.18-inch margins.';
const _margins = 'Margins in inches: top, left, bottom, right.';
const _textBounds = "The text's bounds as top, left, bottom, right; 15 pixels tall for one line.";
const _tagEntry = Rec('ViTagEntry', 'One tag: a length-prefixed name and its value.', [
  Int('nameLength', Word.u32, '', access: Access.none),
  Bytes('name', 'Tag name such as `NI.LV.All.SourceOnly`.', Extent.count('nameLength'), as: 'nameBytes'),
  Variant(
    'value',
    'The value, a flattened variant: behind a u32 of its length from LabVIEW 15, bare from LabVIEW 8, and before '
        'that behind a u32 that counts itself too.',
    bareFrom: (8, 0),
    lengthPrefixedFrom: (15, 0),
  ),
]);
const _ccstString = Rec('CcstString', 'One length-prefixed string.', [
  Int('length', Word.u32, '', access: Access.none),
  Bytes('text', '', Extent.count('length')),
]);

const _chunkTag = Const.text('chunkTag', 'CODE', '"CODE".');
const _selfOffset = Int('selfOffset', Word.u32, 'The offset of the chunk within the body.', little: true);
const located = [
  Rec('CodeChunkBare32', 'The bare `CODE` chunk of 32-bit code, at the offset the header points to.', [
    _chunkTag,
    Words('zeros', Word.u32, 'Zero in all but one corpus file, a LabVIEW 7.0 save.', Extent.length(3), little: true),
    _selfOffset,
  ]),
  Rec('CodeChunkBare64', 'The bare `CODE` chunk of 64-bit code.', [
    _chunkTag,
    Words('zeros', Word.u32, 'Zero in all but one corpus file, a LabVIEW 7.0 save.', Extent.length(7), little: true),
    _selfOffset,
    Int('zero', Word.u32, 'Zero in all but one corpus file, a LabVIEW 7.0 save.', little: true),
  ]),
  Rec('CodeTableHead32', 'The head of the symbol-table `CODE` chunk of 32-bit code; the names follow.', [
    _chunkTag,
    Words('zeros', Word.u32, 'Zero in all but one corpus file, a LabVIEW 7.0 save.', Extent.length(3), little: true),
    _selfOffset,
    Int('count', Word.u32, 'Symbol names that follow.', little: true),
  ]),
  Rec('CodeTableHead64', 'The head of the symbol-table `CODE` chunk of 64-bit code; the names follow.', [
    _chunkTag,
    Int('codeImageSize', Word.u32, 'Role TODO.', little: true),
    Words('zeros', Word.u32, 'Zero in all but one corpus file, a LabVIEW 7.0 save.', Extent.length(4), little: true),
    _selfOffset,
    Int('zero', Word.u32, 'Zero in all but one corpus file, a LabVIEW 7.0 save.', little: true),
    Int('count', Word.u32, 'Symbol names that follow.', little: true),
  ]),
];
