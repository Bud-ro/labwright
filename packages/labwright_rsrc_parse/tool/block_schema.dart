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
  const Extent.length(int this.length) : count = null;
  const Extent.count(String this.count) : length = null;
  const Extent.rest() : length = null, count = null;
  final int? length;
  final String? count;
  bool get isRest => length == null && count == null;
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
  const Int(super.name, this.word, super.doc, {this.little = false, super.as, super.access, super.optional});
  final Word word;
  final bool little;
}

final class Float extends Fld {
  const Float(super.name, super.doc, {this.little = false, super.as, super.access, super.optional});
  final bool little;
}

final class Bytes extends Fld {
  const Bytes(super.name, super.doc, this.extent, {super.as, super.access, super.optional});
  final Extent extent;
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
  const PStr(super.name, super.doc, {super.as, super.access, super.optional});
}

final class PStrs extends Fld {
  const PStrs(super.name, super.doc, this.extent, {this.indexed = false, super.access = Access.none});
  final Extent extent;
  final bool indexed;
}

final class Records extends Fld {
  const Records(super.name, this.record, super.doc, this.extent, {this.indexed = false, super.access = Access.none});
  final Rec record;
  final Extent extent;
  final bool indexed;
}

class Rec {
  const Rec(this.name, this.doc, this.fields);
  final String name;
  final String doc;
  final List<Fld> fields;
}

class Block {
  const Block(this.name, this.tags, this.title, this.doc, this.fields);
  final String name;
  final List<String> tags;
  final String title;
  final String doc;
  final List<Fld> fields;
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
];
