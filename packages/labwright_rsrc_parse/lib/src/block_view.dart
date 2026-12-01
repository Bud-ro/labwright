import 'dart:typed_data';

import 'byte_layout.dart';
import 'byte_record.dart';
import 'doc/vi_doc.dart';
import 'generated/catalogue.dart';
import 'generated/doc_tables.dart';
import 'viparse.dart' show ViFormatException;

const int unlocatedOffset = 0;

abstract base class BlockView extends ByteRecord {
  BlockView(BlockLayout layout, BlockTag tag, Uint8List bytes) : this._(layout, ViSection.loose(tag.tag, bytes), bytes);
  BlockView.ofSection(BlockLayout layout, BlockTag tag, ViSection section)
    : this._(layout, _declares(section, layout) ? section : ViSection.loose(tag.tag, section.bytes), section.bytes);
  BlockView._(BlockLayout layout, this.section, Uint8List bytes) : super.decoded(bytes) {
    if (!_declares(section, layout)) throw StateError('${section.tag} does not declare the layout ${layout.name}');
    final rows = section.doc.tables.blockDecode;
    final fault = BlockFault.of(rows.fault[section.row]);
    if (fault != BlockFault.none) {
      throw ViFormatException('${section.tag}: ${fault.name} at ${rows.faultAt[section.row]}');
    }
  }
  final ViSection section;
  int get itemCount => section.doc.tables.blockDecode.itemsCount[section.row];
  int itemAt(int index) =>
      section.doc.tables.blockItem.at[section.doc.tables.blockDecode.itemsFirst[section.row] + index];
  ByteData placed(Field field, int slot) => ByteData.sublistView(view, itemAt(slot) - field.offset);
  static bool _declares(ViSection section, BlockLayout layout) {
    final rows = section.doc.tables.blockDecode;
    return section.row < rows.length && rows.layout[section.row] == layout.index;
  }
}
