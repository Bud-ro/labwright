/// `DFDS` - Default Data Space: [ViDataSpace]
///
/// The saved value of every data-space type whose `TM80` entry stores one, flattened back to
/// back in map order with no header, laid out by a [DfdsContext]: the types, the map and the
/// saving version. Which entries store a value is decided by their flag word
/// ([TypeMapFlag]): entries with [TypeMapFlag.hasSaveData] or [TypeMapFlag.storedValue0]
/// store the whole value, entries with [TypeMapFlag.unstored3], [TypeMapFlag.unstored10] or
/// [TypeMapFlag.unstored11] store nothing, and a cluster entry with
/// [TypeMapFlag.frontPanelOperation], [TypeMapFlag.chartHistory], [TypeMapFlag.member3Stored]
/// or [TypeMapFlag.member2Stored] stores only the members that flag names. The section
/// usually stores the payload in the zlib envelope that [ViSection.bytes] opens, and
/// sometimes plain; the layout is the inflated body.
///
/// A value is flattened by its type, big-endian:
///
/// ```text
/// type                        flattened value
/// numeric, enum, boolean      the value, ViNumericType.width (or the enum's, unit's or
///                             boolean's width) bytes
/// string, picture, tag        [u32 length][bytes]
/// path                        [4cc PTH0/PTH1/PTH2][u32 length][bytes]
/// C string, Pascal string     u32
/// array                       [u32 size per dimension][elements]; an array data pointer is a u32
/// cluster                     the members in order
/// typedef                     the base's value
/// variant                     [u32 version] then, from LabVIEW 8.6, [u2p2 topLevelIndex] and the
///                             value of that top-level type (1-based; 0 is an empty variant),
///                             before 8.6 [u32 typeCount][descriptors][u2p2 hasValue][u2p2 index]
///                             [value]; then [u32 attributeCount] and per attribute
///                             [u32 nameLength][name][variant]
/// measure data                by ViMeasureDataFlavor: a waveform is [u8[16] t0][f64 dt]
///                             [u32 count][samples][error cluster][variant], an error cluster
///                             being [u8 status][i32 code][u32 length][source]; a timestamp is
///                             u8[16]; a digital table is [u32 count][u32 transitions]
///                             [u32 rows][u32 columns][u8 data]; a digital waveform replaces the
///                             samples with a digital table; dynamic data is [u32 count] f64
///                             waveforms
/// refnum                      u32, or as ViRefnumKind says for the resource, tag and class kinds
/// fixed point                 8 bytes
/// pointer                     nothing from LabVIEW 8.6, u32 before; a pointer-to is a u32
/// block, aligned block        the size word of the descriptor in bytes
/// repeated block              the client's value, count times
/// void, void block, marker    nothing
/// ```
///
/// ```text
/// offset  size  field    type       meaning
/// 0       rest  slots    DfdsSlot[] One flattened value per storing type-map entry, in map order.
///   +0    rest  value    u8[]       The entry's value flattened by its type, see the library doc.
/// ```
library;

import 'dart:typed_data';

import '../byte_layout.dart';
import '../byte_record.dart';
import '../doc/vi_doc.dart' show ViDoc, ViSection;
import '../generated/block_views.dart';
import '../generated/catalogue.dart' show BlockTag;
import '../generated/doc_tables.dart';
import '../viparse.dart' show ViFormatException;
import 'TM80_type_map.dart';
import 'VCTP_type_pool.dart';
import 'vers_version.dart';

/// One slot of the data space.
abstract final class DfdsSlot {
  static const value = Bytes(0); // The entry's value flattened by its type, see the library doc.

  static const layout = ByteLayout([value]);
}

/// The types, the type map and the saving version a data space is laid out by.
final class DfdsContext {
  /// The word-list map form: entries index the top-level list of [pool].
  DfdsContext.indexed(ViTypePool this.pool, ViTypeMapIndexed map, this.version) : typeMap = map, _space = null;

  /// The inline map form of saves before the type pool: entries index the map's own
  /// descriptors.
  DfdsContext.inline(ViTypeMapInline map, this.version) : pool = null, typeMap = map, _space = null;

  DfdsContext._(this.pool, this.typeMap, this.version, this._space);

  final ViTypePool? pool;

  final ViTypeMap typeMap;

  final ViVersionWord version;

  final ViSection? _space;

  int? _rowFor(Uint8List bytes) {
    final space = _space;
    if (space == null || !_sameBytes(space.bytes, bytes)) return null;
    final tables = space.doc.tables, spaces = tables.dataSpace;
    for (var row = 0; row < spaces.length; row++) {
      if (spaces.section[row] != space.row) continue;
      final map = typeMap, held = pool?.section;
      final sameMap = identical(map.section.doc, space.doc) && spaces.map[row] == map.row;
      final samePool =
          map is ViTypeMapInline ||
          held != null &&
              identical(held.doc, space.doc) &&
              spaces.pool[row] >= 0 &&
              tables.typePool.section[spaces.pool[row]] == held.row;
      return sameMap && samePool && spaces.version[row] == version.word ? row : null;
    }
    return null;
  }
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  if (identical(a.buffer, b.buffer) && a.offsetInBytes == b.offsetInBytes) return true;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The context of every `DFDS` section of a VI, keyed by section index: the `TM80` with the
/// same index (or the only one), the `VCTP` for the indexed map form, and the `vers` version
/// word. A VI without a type map, a version word, or a type pool for an indexed map has none.
Map<int, DfdsContext> dataSpaceContexts(Iterable<ViSection> sections) {
  ViVersionWord? version;
  ViTypePool? pool;
  final maps = <int, ViTypeMap>{};
  final dataSpaces = <ViSection>[];
  for (final section in sections) {
    switch (section.tag) {
      case 'vers':
        version ??= ViVersBlock.ofSection(section).versionWord;
      case 'VCTP':
        pool ??= ViTypePool.ofSection(section);
      case 'TM80':
        maps[section.index] = ViTypeMap.ofSection(section);
      case 'DFDS':
        dataSpaces.add(section);
    }
  }
  if (version == null) return const {};
  if (maps.isEmpty) return const {};
  return {
    for (final space in dataSpaces)
      if (switch (maps[space.index] ?? maps.values.first) {
            final ViTypeMapInline map => DfdsContext._(null, map, version, space),
            final ViTypeMapIndexed map => pool == null ? null : DfdsContext._(pool, map, version, space),
          }
          case final context?)
        space.index: context,
  };
}

/// One stored value: the whole value of the type-map entry [entryIndex].
final class DataSpaceSlot {
  const DataSpaceSlot({
    required this.entryIndex,
    required this.topLevelIndex,
    required this.offset,
    required this.length,
  });

  final int entryIndex;

  final int topLevelIndex;

  final int offset;

  final int length;
}

final class ViDataSpace extends ByteRecord {
  ViDataSpace._(Uint8List bytes, this._tables, this._row) : super(bytes, layout) {
    final fault = _tables.dataSpace.fault[_row];
    if (fault != DataSpaceFault.none.index) {
      throw ViFormatException(
        'default data space: ${DataSpaceFault.of(fault).name} at ${_tables.dataSpace.faultAt[_row]}',
      );
    }
  }

  factory ViDataSpace(Uint8List bytes, DfdsContext context) {
    if (context._rowFor(bytes) case final row?) return ViDataSpace._(bytes, context._space!.doc.tables, row);
    final version = Uint8List(4)..buffer.asByteData().setUint32(0, context.version.word);
    final doc = ViDoc.loose([
      (tag: BlockTag.vers.tag, bytes: version),
      if (context.pool case final pool?) (tag: BlockTag.vctp.tag, bytes: pool.serialize()),
      (tag: BlockTag.tm80.tag, bytes: context.typeMap.serialize()),
      (tag: BlockTag.dfds.tag, bytes: bytes),
    ]);
    return ViDataSpace._(bytes, doc.tables, 0);
  }

  final DocTables _tables;

  final int _row;

  DataSpaceSlotTable get _slotRows => _tables.dataSpaceSlot;

  int get _first => _tables.dataSpace.slotsFirst[_row];

  int get slotCount => _tables.dataSpace.slotsCount[_row];

  DataSpaceSlot slotAt(int index) {
    final row = _first + RangeError.checkValidIndex(index, this, null, slotCount);
    return DataSpaceSlot(
      entryIndex: _slotRows.entry[row],
      topLevelIndex: _slotRows.topLevel[row],
      offset: _slotRows.bytesAt[row],
      length: _slotRows.bytesLen[row],
    );
  }

  List<DataSpaceSlot> get slots => [for (var i = 0; i < slotCount; i++) slotAt(i)];

  Uint8List slotBytes(int index) {
    final row = _first + RangeError.checkValidIndex(index, this, null, slotCount);
    return Uint8List.sublistView(view, _slotRows.bytesAt[row], _slotRows.bytesAt[row] + _slotRows.bytesLen[row]);
  }

  static const _slots = Entries(
    0,
    DfdsSlot.layout,
  ); // One flattened value per storing type-map entry, in map order.

  static const layout = ByteLayout([_slots]);
}
