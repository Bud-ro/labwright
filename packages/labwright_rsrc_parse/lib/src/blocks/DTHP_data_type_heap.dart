/// `DTHP` - Data-Type Heap Table: [ViDataTypeHeap]
///
/// Where the heap's type-descriptor indices start within the `VCTP` top-level list. The
/// common form is two words; saves before the type pool existed hold the heap's types
/// inline instead: a zero word, a count, that many descriptors in the `VCTP` grammar, then
/// a counted list of indices into those descriptors.
///
/// ```text
/// DTHP:
/// offset  size  field              type   meaning
/// 0       2     heapTypeCount      u16    Number of heap types.
/// 2       2     firstTopLevelIndex u16    1-based top-level index of the first heap type.
/// ViDataTypeHeapWord:
/// offset  size  field    type   meaning
/// 0       2     word     u16    Role TODO.
/// ViDataTypeHeapInline:
/// offset  size         field       type                  meaning
/// 0       2            zero        u16                   Zero; selects the inline form.
/// 2       2            count       u16                   Number of inline descriptors.
/// 4       …            descriptors VctpDescriptor[count] Descriptors in the VCTP grammar.
///   +0    2            length      u16                   Bytes of the descriptor.
///   +2    1            flags       u8                    Bit set, see ViTypeFlag.
///   +3    1            typeCode    u8                    See TypeCode and ViDataType.
///   +4    rest         body        u8[]                  Shape selected by typeCode, see the ViType
///                                                        subclasses.
///   +…    …            label       pstr                  After the body when flag 0x40 is set, padded to an
///                                                        even length.
/// …       2            entryCount  u16                   Number of heap entries, after the descriptors.
/// …       2·entryCount entries     u16[entryCount]       Inline type index per heap entry.
/// ViDataTypeHeapRetained:
/// offset  size  field    type   meaning
/// 0       rest  body            not decoded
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

sealed class ViDataTypeHeap extends ByteRecord {
  ViDataTypeHeap._(this._section, this._row, Uint8List bytes, {required ByteLayout layout}) : super(bytes, layout);

  factory ViDataTypeHeap(Uint8List bytes) => ViDataTypeHeap.ofSection(ViSection.loose(BlockTag.dthp.tag, bytes));

  factory ViDataTypeHeap.ofSection(ViSection section) {
    final heaps = section.doc.tables.typeHeap;
    for (var row = 0; row < heaps.length; row++) {
      if (heaps.section[row] != section.row) continue;
      if (heaps.fault[row] != TypeHeapFault.none.index) {
        throw ViFormatException(
          'data-type heap table: ${TypeHeapFault.of(heaps.fault[row]).name} at ${heaps.faultAt[row]}',
        );
      }
      final bytes = section.bytes;
      return switch (TypeHeapForm.of(heaps.form[row])) {
        TypeHeapForm.word => ViDataTypeHeapWord._(section, row, bytes),
        TypeHeapForm.compact => ViDataTypeHeapCompact._(section, row, bytes),
        TypeHeapForm.inlined => ViDataTypeHeapInline._(section, row, bytes),
        TypeHeapForm.retained => ViDataTypeHeapRetained._(section, row, bytes),
      };
    }
    return ViDataTypeHeap(section.bytes);
  }

  final ViSection _section;

  final int _row;

  TypeHeapTable get _heaps => _section.doc.tables.typeHeap;
}

/// The two-word form.
final class ViDataTypeHeapCompact extends ViDataTypeHeap {
  ViDataTypeHeapCompact._(super.section, super.row, super.bytes) : super._(layout: layout);

  /// Number of heap types.
  int get heapTypeCount => _heaps.heapTypeCount[_row];

  /// 1-based top-level index of the first heap type.
  int get firstTopLevelIndex => _heaps.firstTopLevelIndex[_row];

  /// A heap typeDescIndex is 1-based within the run that starts at the 1-based [firstTopLevelIndex].
  int get viTypeIndexBase => firstTopLevelIndex - 2;

  static const _heapTypeCount = U16(0);
  static const _firstTopLevelIndex = U16(2);

  static const layout = ByteLayout([_heapTypeCount, _firstTopLevelIndex]);
}

/// A single word.
final class ViDataTypeHeapWord extends ViDataTypeHeap {
  ViDataTypeHeapWord._(super.section, super.row, super.bytes) : super._(layout: layout);

  /// Role TODO.
  int get word => _heaps.heapTypeCount[_row];

  static const _word = U16(0);

  static const layout = ByteLayout([_word]);
}

/// The inline form: the heap's types in the `VCTP` descriptor grammar, and the heap entries
/// that index them.
final class ViDataTypeHeapInline extends ViDataTypeHeap {
  ViDataTypeHeapInline._(super.section, super.row, super.bytes) : super._(layout: layout);

  late final ViTypeRun _run = ViTypeRun.ofPool(_section.doc, _heaps.pool[_row], Uint8List.sublistView(view));

  List<ViType> get types => _run.types;

  /// Number of heap entries.
  int get count => _run.topLevelCount;

  int typeIndexAt(int index) => _run.topLevelIndexAt(RangeError.checkValidIndex(index, this, null, count));

  static const _zero = U16(0); // Zero; selects the inline form.
  static const _count = U16(2); // Number of inline descriptors.
  static const _descriptors = Entries(4, VctpDescriptor.layout, count: _count); // Descriptors in the VCTP grammar.
  static const _entryCount = U16(4); // Number of heap entries, after the descriptors.
  static const _entries = U16List(6, count: _entryCount); // Inline type index per heap entry.

  static const layout = ByteLayout([_zero, _count, _descriptors, _entryCount, _entries]);
}

/// A body no form covers, retained undecoded.
final class ViDataTypeHeapRetained extends ViDataTypeHeap {
  ViDataTypeHeapRetained._(super.section, super.row, super.bytes) : super._(layout: layout);

  static const _body = Unknown(0);

  static const layout = ByteLayout([_body]);
}
