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
/// 0       32     headerCopy      ViHeader  repeats the file header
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

import 'doc/produce_doc.dart';
import 'generated/doc_tables.dart';
import 'viparse.dart' show ViFormatException;

/// Where the parts of a file's info area lie. Offsets are within [info], the info area.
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

  /// Locates the info area of [file]; throws [ViFormatException] when the header, the info
  /// area's copy of it or the block list is not in range.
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

  /// Offset of the block list.
  final int blockListRel;

  /// The stored block count: one less than the entries when [hasFinalEntry].
  final int blockCount;

  /// Whether a printable entry follows the counted ones; its descriptor lives in the name-table
  /// header.
  final bool hasFinalEntry;

  /// How many 20-byte descriptors sit cleanly between the pre-gap and the name table; zero
  /// when the descriptor run does not, and then [nameTableAt] is the end of the block list.
  final int descriptorCount;

  /// Where the bytes after the descriptors start.
  final int nameTableAt;

  /// The VI name's Pascal string, [nameAt] to [nameEnd]; empty when the info area has none.
  final int nameAt, nameEnd;

  late final ByteData _view = ByteData.sublistView(info);

  /// The 12 bytes at 32; the third word is a marker, roles TODO.
  Uint8List get reservedA => Uint8List.sublistView(info, RsrcLayout.reservedA, RsrcLayout.blockListRel);

  /// The bytes between offset 48 and the block list.
  Uint8List get reservedB => Uint8List.sublistView(info, RsrcLayout.viNameOffset, blockListRel);

  int? get viNameOffset => reservedB.length == 4 ? _view.getUint32(RsrcLayout.viNameOffset) : null;

  int get blockListLength => 4 + (blockCount + (hasFinalEntry ? 1 : 0)) * RsrcLayout.blockEntrySize;

  /// The tag, stored section count and descriptor offset of block-list entry [index].
  ({String tag, int sectionCountMinus1, int descRel}) entry(int index) {
    final at = blockListRel + 4 + index * RsrcLayout.blockEntrySize;
    return (
      tag: String.fromCharCodes(info, at, at + 4),
      sectionCountMinus1: _view.getUint32(at + 4),
      descRel: _view.getUint32(at + 8),
    );
  }

  /// Where the 8-byte pre-gap starts; null without a clean descriptor run.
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

  /// The bytes between the descriptors and the VI name.
  Uint8List get nameTableHeader => Uint8List.sublistView(info, nameTableAt, nameAt);

  /// The VI name's Pascal string, length byte included.
  Uint8List get nameRecord => Uint8List.sublistView(info, nameAt, nameEnd);

  /// The bytes after the name record, which an XControl facade's name table carries.
  Uint8List get nameTableRest => Uint8List.sublistView(info, nameEnd);

  String? get name => nameAt == nameEnd ? null : String.fromCharCodes(info, nameAt + 1, nameEnd);

  /// The second word of a 12-byte name-table header.
  int? get nameTableSecRel => nameAt - nameTableAt == RsrcLayout.nameTableHeaderSize
      ? _view.getUint32(nameTableAt + RsrcLayout.nameTableSecRel)
      : null;

  /// The final entry's `secRel`, which is [nameTableSecRel] when the entry's descriptor offset
  /// names the name-table header.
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
