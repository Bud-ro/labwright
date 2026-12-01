/// `TM80` - Data-Space Type Map: [ViTypeMap]
///
/// One flag word per top-level `VCTP` type, selecting its data-space role. Words are 2
/// bytes, or 4 with the high bit set to carry the value in the low 31 bits. Saves before the
/// type pool existed hold the types inline instead: a zero word, a count, that many
/// descriptors in the `VCTP` grammar, then the map itself as a count of (type index, flags)
/// word pairs. The section usually stores the payload in the zlib envelope that
/// [ViSection.bytes] opens, and sometimes plain; the layout is the inflated body.
///
/// ```text
/// TM80:
/// offset  size  field      type          meaning
/// 0       …     count      packed        Number of flag words; a leading zero word selects the inline form,
///                                        see ViTypeMapInline.
/// …       …     indexShift packed        The top-level index of the first flag word, after count.
/// …       …     flags      packed[count] Role bits per type; bit 13 marks a saved default value.
/// ViTypeMapInline:
/// offset  size  field       type                  meaning
/// 0       2     zero        u16                   Zero; selects the inline form.
/// 2       2     count       u16                   Number of inline descriptors.
/// 4       …     descriptors VctpDescriptor[count] Descriptors in the VCTP grammar.
///   +0    2     length      u16                   Bytes of the descriptor.
///   +2    1     flags       u8                    Bit set, see ViTypeFlag.
///   +3    1     typeCode    u8                    See TypeCode and ViDataType.
///   +4    rest  body        u8[]                  Shape selected by typeCode, see the ViType subclasses.
///   +…    …     label       pstr                  After the body when flag 0x40 is set, padded to an even
///                                                 length.
/// …       …     entryCount  packed                Number of map entries, after the descriptors.
/// …       …     entries     Tm80Entry[entryCount] Inline type index and flags per entry.
///   +0    …     typeIndex   packed                Index into the inline descriptors.
///   +…    …     flags       packed                Data-space role bits, after typeIndex.
/// ```
library;

import 'dart:typed_data';

import '../byte_layout.dart';
import '../byte_record.dart';
import '../doc/vi_doc.dart' show ViSection;
import '../generated/catalogue.dart' show BlockTag;
import '../generated/doc_tables.dart';
import '../viparse.dart' show ViFormatException;
import 'VCTP_type_pool.dart';

/// Bits of a flag word that decide what the default data space (`DFDS`) stores for the
/// entry's type.
enum TypeMapFlag {
  /// `0x0001`: the data space stores the whole value, as with [hasSaveData].
  storedValue0(1 << 0),

  /// `0x0004`: a front-panel operation cluster; the data space stores its member 1, or
  /// member 2 in saves before LabVIEW 10.
  frontPanelOperation(1 << 2),

  /// `0x0008`: nothing is stored.
  unstored3(1 << 3),

  /// `0x0010`: a chart history cluster; the data space stores members 1, 2 and 3.
  chartHistory(1 << 4),

  /// `0x0020`: a cluster whose member 3 alone is stored.
  member3Stored(1 << 5),

  /// `0x0040`: a cluster whose member 2 alone is stored.
  member2Stored(1 << 6),

  /// `0x0200`: the first member a special cluster would store is left out.
  firstMemberSkipped(1 << 9),

  /// `0x0400`: nothing is stored.
  unstored10(1 << 10),

  /// `0x0800`: nothing is stored.
  unstored11(1 << 11),

  /// `0x2000`: the data space stores the whole value.
  hasSaveData(1 << 13);

  const TypeMapFlag(this.mask);

  final int mask;

  bool isSetIn(int flags) => flags & mask != 0;
}

sealed class ViTypeMap extends ByteRecord {
  ViTypeMap._(this._section, this._row, Uint8List bytes, {required ByteLayout layout}) : super(bytes, layout);

  factory ViTypeMap(Uint8List bytes) => ViTypeMap.ofSection(ViSection.loose(BlockTag.tm80.tag, bytes));

  factory ViTypeMap.ofSection(ViSection section) {
    final maps = section.doc.tables.typeMap;
    for (var row = 0; row < maps.length; row++) {
      if (maps.section[row] != section.row) continue;
      if (maps.fault[row] != TypeMapFault.none.index) {
        throw ViFormatException('type map: ${TypeMapFault.of(maps.fault[row]).name} at ${maps.faultAt[row]}');
      }
      return maps.form[row] == TypeMapForm.inlined.index
          ? ViTypeMapInline._(section, row, section.bytes)
          : ViTypeMapIndexed._(section, row, section.bytes);
    }
    return ViTypeMap(section.bytes);
  }

  final ViSection _section;

  final int _row;

  TypeMapTable get _maps => _section.doc.tables.typeMap;

  TypeMapEntryTable get _entryRows => _section.doc.tables.typeMapEntry;

  int get count => _maps.entriesCount[_row];

  int flagsAt(int index) =>
      _entryRows.flags[_maps.entriesFirst[_row] + RangeError.checkValidIndex(index, this, null, count)];
}

/// The word-list form: flags indexed by top-level type.
final class ViTypeMapIndexed extends ViTypeMap {
  ViTypeMapIndexed._(super.section, super.row, super.bytes) : super._(layout: layout);

  /// Number of flag words; a leading zero word selects the inline form, see [ViTypeMapInline].
  @override
  int get count => super.count;

  /// The top-level index of the first flag word, after count.
  int get indexShift => _maps.indexShift[_row];

  /// Data-space role bits of a top-level type; bit 13 marks a saved default value.
  @override
  int flagsAt(int index) => super.flagsAt(index);

  static const _count = PackedWord(0);
  static const _indexShift = PackedWord(2);
  static const _flags = PackedWordList(4, count: _count); // Role bits per type; bit 13 marks a saved default value.

  static const layout = ByteLayout([_count, _indexShift, _flags]);
}

/// The inline form: the types themselves in the `VCTP` descriptor grammar, and the map
/// entries that index them.
final class ViTypeMapInline extends ViTypeMap {
  ViTypeMapInline._(super.section, super.row, super.bytes) : super._(layout: layout);

  late final List<ViType> types = ViTypeRun.ofPool(_section.doc, _maps.pool[_row], Uint8List.sublistView(view)).types;

  int typeIndexAt(int index) =>
      _entryRows.typeIndex[_maps.entriesFirst[_row] + RangeError.checkValidIndex(index, this, null, count)];

  static const _zero = U16(0); // Zero; selects the inline form.
  static const _count = U16(2); // Number of inline descriptors.
  static const _descriptors = Entries(4, VctpDescriptor.layout, count: _count); // Descriptors in the VCTP grammar.
  static const _entryCount = PackedWord(4); // Number of map entries, after the descriptors.
  static const _entries = Entries(6, Tm80Entry.layout, count: _entryCount); // Inline type index and flags per entry.

  static const layout = ByteLayout([_zero, _count, _descriptors, _entryCount, _entries]);
}

/// One map entry of the inline form.
abstract final class Tm80Entry {
  static const typeIndex = PackedWord(0); // Index into the inline descriptors.
  static const flags = PackedWord(2); // Data-space role bits, after typeIndex.

  static const layout = ByteLayout([typeIndex, flags]);
}
