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
/// 48      4      viNameOffset    u32       offset of the trailing VI name, when the block list starts at 52
/// …       4      blockCount      u32       one less than the entries that follow
/// …       12×n   blockList       entry[]   [4cc tag][u32 sectionCount - 1][u32 descRel]
/// …       8      preGap          [u32 TODO][u32 namespace]
/// …       20×m   descriptors     entry[]   [u32 TODO][u32 secRel][u32 TODO][u32 nameRef][u32 namespace],
///                                          descRel counts from blockListRel + 8
/// …       12     nameTableHeader           u32 at 4 is the final entry's secRel
/// …       rest   viName          pstr      the VI name
/// ```
///
/// Every section's payload sits at `dataOffset + secRel` behind its own `u32` length. The
/// namespace word selects the file's own sections or the embedded ones, see [SectionSpace].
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
  static const viNameOffset = 0x30;
  static const minNameOffset = 0x34;
  static const blockEntrySize = 12;
  static const descriptorsAfterBlockList = 8;
  static const preGapSize = 8;
  static const descriptorSize = 20;
  static const descriptorSecRel = 4;
  static const descriptorSpace = 16;
  static const nameTableHeaderSize = 12;
  static const nameTableSecRel = 4;
  static const maxBlockCount = 100000;
  static const spaceWords = [0xFFFFFFFF, 0];
  static void requireMagic(Uint8List bytes, [int at = 0]) {
    for (var i = 0; i < magic.length; i++) {
      if (bytes[at + i] != magic[i]) throw ViFormatException('not an RSRC/.vi file (bad magic)');
    }
  }
}

bool isPrintableAscii(int byte) => byte >= 0x20 && byte < 0x7f;

bool allPrintable(Uint8List bytes, int start, int end) {
  for (var i = start; i < end; i++) {
    if (!isPrintableAscii(bytes[i])) return false;
  }
  return true;
}

int? trailingPascalStart(Uint8List bytes) {
  final maxLen = (bytes.length - 1).clamp(0, 255);
  for (var len = maxLen; len >= 1; len--) {
    final at = bytes.length - 1 - len;
    if (bytes[at] == len && allPrintable(bytes, at + 1, bytes.length)) return at;
  }
  return null;
}

int fourCcWord(String tag) {
  if (tag.length != 4) throw ArgumentError.value(tag, 'tag', 'not four characters');
  return ByteData.sublistView(Uint8List.fromList(tag.codeUnits)).getUint32(0);
}

String fourCcText(int word) => String.fromCharCodes((ByteData(4)..setUint32(0, word)).buffer.asUint8List());

final class ViInfoLayout {
  ViInfoLayout._(
    this.info, {
    required this.blockListRel,
    required this.blockCount,
    required this.hasFinalEntry,
    required this.descriptorCount,
    required this.nameTableAt,
    required this.nameAt,
    required this.nameEnd,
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
    if (info.length < RsrcLayout.viNameOffset) throw ViFormatException('info area too small for a subheader');
    final view = ByteData.sublistView(info);
    final blockListRel = view.getUint32(RsrcLayout.blockListRel);
    if (blockListRel < RsrcLayout.viNameOffset || blockListRel > info.length) {
      throw ViFormatException('implausible blockListRel $blockListRel');
    }
    RsrcLayout.requireMagic(info);
    if (blockListRel + 4 > info.length) throw ViFormatException('block list out of range');
    final blockCount = view.getUint32(blockListRel);
    if (blockCount > RsrcLayout.maxBlockCount) throw ViFormatException('implausible block count $blockCount');
    final finalEntryAt = blockListRel + 4 + blockCount * RsrcLayout.blockEntrySize;
    if (finalEntryAt > info.length) throw ViFormatException('block list entries out of range');
    final hasFinalEntry =
        finalEntryAt + RsrcLayout.blockEntrySize <= info.length && allPrintable(info, finalEntryAt, finalEntryAt + 4);
    final preGapAt = finalEntryAt + (hasFinalEntry ? RsrcLayout.blockEntrySize : 0);

    final descBase = blockListRel + RsrcLayout.descriptorsAfterBlockList;
    final maxRecords = info.length ~/ RsrcLayout.descriptorSize;
    var runStart = info.length, runEnd = 0, clean = true;
    for (var block = 0; clean && block < blockCount; block++) {
      final entry = blockListRel + 4 + block * RsrcLayout.blockEntrySize;
      final sectionCount = view.getUint32(entry + 4) + 1;
      for (var index = 0; index < sectionCount && index <= maxRecords; index++) {
        final at = descBase + view.getUint32(entry + 8) + index * RsrcLayout.descriptorSize;
        if (at + RsrcLayout.descriptorSize > info.length) {
          clean = false;
          break;
        }
        if (at < runStart) runStart = at;
        if (at + RsrcLayout.descriptorSize > runEnd) runEnd = at + RsrcLayout.descriptorSize;
      }
    }
    clean =
        clean &&
        runEnd > runStart &&
        runStart == preGapAt + RsrcLayout.preGapSize &&
        (runEnd - runStart) % RsrcLayout.descriptorSize == 0;
    final nameTableAt = clean ? runEnd : preGapAt;
    var nameAt = info.length, nameEnd = info.length;
    final declared = blockListRel == RsrcLayout.minNameOffset ? view.getUint32(RsrcLayout.viNameOffset) : null;
    if (clean &&
        declared != null &&
        declared >= nameTableAt &&
        declared < info.length &&
        info[declared] > 0 &&
        declared + 1 + info[declared] <= info.length) {
      nameAt = declared;
      nameEnd = declared + 1 + info[declared];
    } else if (trailingPascalStart(Uint8List.sublistView(info, nameTableAt)) case final start?) {
      nameAt = nameTableAt + start;
    }
    return ViInfoLayout._(
      info,
      blockListRel: blockListRel,
      blockCount: blockCount,
      hasFinalEntry: hasFinalEntry,
      descriptorCount: clean ? (runEnd - runStart) ~/ RsrcLayout.descriptorSize : 0,
      nameTableAt: nameTableAt,
      nameAt: nameAt,
      nameEnd: nameEnd,
    );
  }
  final Uint8List info;
  final int blockListRel;
  final int blockCount;
  final bool hasFinalEntry;
  final int descriptorCount;
  final int nameTableAt;
  final int nameAt, nameEnd;
  late final ByteData _view = ByteData.sublistView(info);

  /// The 12 bytes at 32; the third word is a marker, roles TODO.
  Uint8List get reservedA => Uint8List.sublistView(info, RsrcLayout.reservedA, RsrcLayout.blockListRel);

  /// The bytes between offset 48 and the block list.
  Uint8List get reservedB => Uint8List.sublistView(info, RsrcLayout.viNameOffset, blockListRel);
  int? get viNameOffset => reservedB.length == 4 ? _view.getUint32(RsrcLayout.viNameOffset) : null;
  int get blockListLength => 4 + (blockCount + (hasFinalEntry ? 1 : 0)) * RsrcLayout.blockEntrySize;
  ({String tag, int sectionCountMinus1, int descRel}) entry(int index) {
    final at = blockListRel + 4 + index * RsrcLayout.blockEntrySize;
    return (
      tag: String.fromCharCodes(info, at, at + 4),
      sectionCountMinus1: _view.getUint32(at + 4),
      descRel: _view.getUint32(at + 8),
    );
  }

  int? get preGapAt => descriptorCount == 0 ? null : blockListRel + blockListLength;

  /// The pre-gap's first word. TODO: not decoded.
  int? get preGapWord0 => preGapAt == null ? null : _view.getUint32(preGapAt!);

  /// The pre-gap's second word: [SectionSpace.own]'s word when the file carries embedded
  /// sections, else 0.
  int? get preGapFlags => preGapAt == null ? null : _view.getUint32(preGapAt! + 4);
  int get descriptorsAt => blockListRel + blockListLength + RsrcLayout.preGapSize;

  /// The five words of descriptor [index]: TODO, `secRel`, TODO, the name reference (TODO: the
  /// name table it indexes is not located) and the namespace word.
  ({int word0, int secRel, int word8, int nameRef, int word16}) descriptor(int index) {
    final at = descriptorsAt + index * RsrcLayout.descriptorSize;
    return (
      word0: _view.getUint32(at),
      secRel: _view.getUint32(at + RsrcLayout.descriptorSecRel),
      word8: _view.getUint32(at + 8),
      nameRef: _view.getUint32(at + 12),
      word16: _view.getUint32(at + RsrcLayout.descriptorSpace),
    );
  }

  Uint8List get nameTableHeader => Uint8List.sublistView(info, nameTableAt, nameAt);
  Uint8List get nameRecord => Uint8List.sublistView(info, nameAt, nameEnd);

  /// The bytes after the name record, which an XControl facade's name table carries.
  Uint8List get nameTableRest => Uint8List.sublistView(info, nameEnd);
  String? get name => nameAt == nameEnd ? null : String.fromCharCodes(info, nameAt + 1, nameEnd);
  int? get nameTableSecRel => nameAt - nameTableAt == RsrcLayout.nameTableHeaderSize
      ? _view.getUint32(nameTableAt + RsrcLayout.nameTableSecRel)
      : null;
  int? get finalEntrySecRel =>
      hasFinalEntry &&
          descriptorCount != 0 &&
          blockListRel + RsrcLayout.descriptorsAfterBlockList + entry(blockCount).descRel == nameTableAt
      ? nameTableSecRel
      : null;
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
  final secRels = <int>{for (var row = 0; row < container.ownSections[0]; row++) sections.secRel[row]}.toList()..sort();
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
