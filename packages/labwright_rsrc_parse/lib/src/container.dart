/// The RSRC container: a 32-byte header, a data area of `[u32 length][payload]` sections,
/// and an info area that repeats the header, lists every block, and describes each section.
///
/// ```text
/// offset  size   field           type      meaning
/// 0       6      magic           bytes     "RSRC\r\n"
/// 6       2      formatVersion   u16
/// 8       4      fileType        4cc       LVIN for a VI, LVCC for a control
/// 12      4      creator         4cc
/// 16      4      infoOffset      u32       start of the info area
/// 20      4      infoSize        u32
/// 24      4      dataOffset      u32       start of the data area
/// 28      4      dataSize        u32
/// ```
///
/// Info area, offsets relative to `infoOffset`:
///
/// ```text
/// offset  size   field           type      meaning
/// 0       32     headerCopy      header    repeats the file header
/// 32      12     TODO            u32[3]    the third word is a marker; roles TODO
/// 44      4      blockListRel    u32       offset of the block list within the info area
/// 48      4      nameTableRel    u32       offset of the name table within the info area, when the block
///                                          list starts at 52
/// …       4      blockCount      u32       one less than the entries that follow
/// …       12×n   blockList       entry[]   [4cc tag][u32 sectionCount - 1][u32 descRel], descRel counts
///                                          from blockListRel
/// …       20×m   descriptors     entry[]   [i32 sectionId][u32 nameOffset][u32 TODO][u32 secRel][u32 TODO],
///                                          each block's run after the one before it
/// …       rest   names           pstr[]    the name table: a named section's name sits at its nameOffset
/// ```
///
/// Every section's payload sits at `dataOffset + secRel` behind its own `u32` length.
/// [ViInfoLayout] locates the parts of the info area; [ViDoc.emit] re-emits a file with edited
/// sections.
library;

import 'dart:typed_data';

import 'generated/doc_tables.dart';
import 'viparse.dart' show ViFormatException;

abstract final class RsrcLayout {
  static const magic = [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a];
  static const headerSize = 32;
  static const formatVersion = 6;
  static const fileType = 8;
  static const creator = 12;
  static const infoOffset = 16;
  static const infoSize = 20;
  static const dataOffset = 24;
  static const dataSize = 28;
  static const reservedA = 32;
  static const blockListRel = 0x2c;
  static const nameTableRel = 0x30;
  static const minBlockListRel = 0x34;
  static const blockEntrySize = 12;
  static const descriptorSize = 20;
  static const descriptorSectionId = 0;
  static const descriptorNameOffset = 4;
  static const descriptorWord8 = 8;
  static const descriptorSecRel = 12;
  static const descriptorWord16 = 16;
  static const unnamed = 0xFFFFFFFF;
  static const maxBlockCount = 100000;
  static void requireMagic(Uint8List bytes, [int at = 0]) {
    for (var i = 0; i < magic.length; i++) {
      if (bytes[at + i] != magic[i]) throw ViFormatException('not an RSRC/.vi file (bad magic)');
    }
  }
}

int fourCcWord(String tag) {
  if (tag.length != 4) throw ArgumentError.value(tag, 'tag', 'not four characters');
  return ByteData.sublistView(Uint8List.fromList(tag.codeUnits)).getUint32(0);
}

String fourCcText(int word) => String.fromCharCodes((ByteData(4)..setUint32(0, word)).buffer.asUint8List());

typedef ViSectionDescriptor = ({int sectionId, int nameOffset, int word8, int secRel, int word16});

final class ViInfoLayout {
  ViInfoLayout._(
    this.info, {
    required this.blockListRel,
    required this.blockCount,
    required this.descriptorCount,
    required this.nameTableAt,
  });
  factory ViInfoLayout.parse(Uint8List file) {
    if (file.length < RsrcLayout.headerSize) throw ViFormatException('too small to be an RSRC file');
    RsrcLayout.requireMagic(file);
    final fileView = ByteData.sublistView(file);
    final infoOffset = fileView.getUint32(RsrcLayout.infoOffset);
    final dataOffset = fileView.getUint32(RsrcLayout.dataOffset);
    if (dataOffset < RsrcLayout.headerSize || dataOffset > infoOffset || infoOffset > file.length) {
      throw ViFormatException(
        'unexpected region order (dataOffset=$dataOffset, infoOffset=$infoOffset, len=${file.length})',
      );
    }
    final info = Uint8List.sublistView(file, infoOffset);
    if (info.length < RsrcLayout.nameTableRel) throw ViFormatException('info area too small for a subheader');
    final view = ByteData.sublistView(info);
    final blockListRel = view.getUint32(RsrcLayout.blockListRel);
    if (blockListRel < RsrcLayout.nameTableRel || blockListRel > info.length) {
      throw ViFormatException('implausible blockListRel $blockListRel');
    }
    RsrcLayout.requireMagic(info);
    if (blockListRel + 4 > info.length) throw ViFormatException('block list out of range');
    final storedCount = view.getUint32(blockListRel);
    if (storedCount > RsrcLayout.maxBlockCount) throw ViFormatException('implausible block count $storedCount');
    final blockCount = storedCount + 1;
    final entries = blockListRel + 4;
    final listEnd = entries + blockCount * RsrcLayout.blockEntrySize;
    if (listEnd > info.length) throw ViFormatException('block list entries out of range');
    int? runEnd = listEnd;
    for (var block = 0; runEnd != null && block < blockCount; block++) {
      final entry = entries + block * RsrcLayout.blockEntrySize;
      final next = runEnd + (view.getUint32(entry + 4) + 1) * RsrcLayout.descriptorSize;
      runEnd = blockListRel + view.getUint32(entry + 8) == runEnd && next <= info.length ? next : null;
    }
    if (runEnd != null &&
        blockListRel == RsrcLayout.minBlockListRel &&
        view.getUint32(RsrcLayout.nameTableRel) != runEnd) {
      runEnd = null;
    }
    return ViInfoLayout._(
      info,
      blockListRel: blockListRel,
      blockCount: blockCount,
      descriptorCount: runEnd == null ? 0 : (runEnd - listEnd) ~/ RsrcLayout.descriptorSize,
      nameTableAt: runEnd ?? listEnd,
    );
  }
  final Uint8List info;
  final int blockListRel;

  final int blockCount;

  final int descriptorCount;

  final int nameTableAt;
  late final ByteData _view = ByteData.sublistView(info);

  /// The 12 bytes at 32; the third word is a marker, roles TODO.
  Uint8List get reservedA => Uint8List.sublistView(info, RsrcLayout.reservedA, RsrcLayout.blockListRel);

  /// The bytes between offset 48 and the block list.
  Uint8List get reservedB => Uint8List.sublistView(info, RsrcLayout.nameTableRel, blockListRel);
  int? get nameTableRel => reservedB.length == 4 ? _view.getUint32(RsrcLayout.nameTableRel) : null;
  int get blockListLength => 4 + blockCount * RsrcLayout.blockEntrySize;
  ({String tag, int sectionCountMinus1, int descRel}) entry(int index) {
    final at = blockListRel + 4 + index * RsrcLayout.blockEntrySize;
    return (
      tag: String.fromCharCodes(info, at, at + 4),
      sectionCountMinus1: _view.getUint32(at + 4),
      descRel: _view.getUint32(at + 8),
    );
  }

  int get descriptorsAt => blockListRel + blockListLength;

  /// Descriptor [index] of the info area, counted across the blocks; `word8` and `word16` are not
  /// yet decoded.
  ViSectionDescriptor descriptor(int index) {
    final at = descriptorsAt + index * RsrcLayout.descriptorSize;
    return (
      sectionId: _view.getInt32(at + RsrcLayout.descriptorSectionId),
      nameOffset: _view.getUint32(at + RsrcLayout.descriptorNameOffset),
      word8: _view.getUint32(at + RsrcLayout.descriptorWord8),
      secRel: _view.getUint32(at + RsrcLayout.descriptorSecRel),
      word16: _view.getUint32(at + RsrcLayout.descriptorWord16),
    );
  }

  Uint8List get nameTable => Uint8List.sublistView(info, nameTableAt);

  String? nameAt(int offset) {
    final names = nameTable;
    if (offset < 0 || offset >= names.length) return null;
    final end = offset + 1 + names[offset];
    return end > names.length ? null : String.fromCharCodes(names, offset + 1, end);
  }

  String? get name => descriptorCount == 0 ? null : nameAt(0);
}

/// One run of the data area: either a section or the bytes between sections.
sealed class ViDataSegment {
  const ViDataSegment(this.bytes);
  final Uint8List bytes;
}

/// Bytes of the data area no section descriptor accounts for.
final class ViGap extends ViDataSegment {
  const ViGap(super.bytes);
}

/// A section's stored payload at [secRel], behind its length word.
final class ViSectionData extends ViDataSegment {
  const ViSectionData(this.secRel, super.bytes);
  final int secRel;
}

List<ViDataSegment> dataSegmentsOf(DocTables t) {
  final container = t.container, sections = t.section;
  final data = Uint8List.sublistView(t.file, container.dataOffset[0], container.infoOffset[0]);
  final view = ByteData.sublistView(data);
  final secRels = <int>{for (var row = 0; row < sections.length; row++) sections.secRel[row]}.toList()..sort();
  final segments = <ViDataSegment>[];
  var pos = 0;
  for (final secRel in secRels) {
    if (secRel < pos || secRel + 4 > data.length) continue;
    if (secRel > pos) segments.add(ViGap(Uint8List.sublistView(data, pos, secRel)));
    final end = secRel + 4 + view.getUint32(secRel);
    if (end > data.length) {
      segments.add(ViGap(Uint8List.sublistView(data, secRel)));
      pos = data.length;
      break;
    }
    segments.add(ViSectionData(secRel, Uint8List.sublistView(data, secRel + 4, end)));
    pos = end;
  }
  if (pos < data.length) segments.add(ViGap(Uint8List.sublistView(data, pos)));
  return segments;
}
