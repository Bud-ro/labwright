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
/// [ViContainer] slices the three regions; [ViInfoArea] parses the info area; [ViVi] re-emits a
/// file with edited sections.
library;

import 'dart:typed_data';

import 'viparse.dart' show ViFormatException, readViSections;

const _maxPlausibleBlockCount = 100000;

/// The 32-byte file header.
class ViHeader {
  ViHeader({
    required this.magic,
    required this.formatVersion,
    required this.fileTypeBytes,
    required this.creatorBytes,
    required this.infoOffset,
    required this.infoSize,
    required this.dataOffset,
    required this.dataSize,
  });

  final Uint8List magic;

  final int formatVersion;

  final Uint8List fileTypeBytes;

  final Uint8List creatorBytes;

  /// Start of the info area within the file.
  final int infoOffset;

  final int infoSize;

  /// Start of the data area within the file.
  final int dataOffset;

  final int dataSize;

  String get fileType => String.fromCharCodes(fileTypeBytes);
  String get creator => String.fromCharCodes(creatorBytes);

  static const int byteSize = 32;

  static const List<int> _magic = [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a];

  static void _requireRsrcMagic(Uint8List bytes) {
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i]) throw ViFormatException('not an RSRC/.vi file (bad magic)');
    }
  }

  factory ViHeader.parse(Uint8List bytes) {
    if (bytes.length < byteSize) throw ViFormatException('too small for an RSRC header');
    _requireRsrcMagic(bytes);
    final view = ByteData.sublistView(bytes);
    return ViHeader(
      magic: Uint8List.fromList(bytes.sublist(0, 6)),
      formatVersion: view.getUint16(6),
      fileTypeBytes: Uint8List.fromList(bytes.sublist(8, 12)),
      creatorBytes: Uint8List.fromList(bytes.sublist(12, 16)),
      infoOffset: view.getUint32(16),
      infoSize: view.getUint32(20),
      dataOffset: view.getUint32(24),
      dataSize: view.getUint32(28),
    );
  }

  ViHeader withDataSize(int dataSize) => ViHeader(
    magic: magic,
    formatVersion: formatVersion,
    fileTypeBytes: fileTypeBytes,
    creatorBytes: creatorBytes,
    infoOffset: dataOffset + dataSize,
    infoSize: infoSize,
    dataOffset: dataOffset,
    dataSize: dataSize,
  );

  Uint8List serialize() {
    final out = Uint8List(byteSize);
    final view = ByteData.sublistView(out);
    out.setRange(0, 6, magic);
    view.setUint16(6, formatVersion);
    out.setRange(8, 12, fileTypeBytes);
    out.setRange(12, 16, creatorBytes);
    view
      ..setUint32(16, infoOffset)
      ..setUint32(20, infoSize)
      ..setUint32(24, dataOffset)
      ..setUint32(28, dataSize);
    return out;
  }
}

/// The info area up to the block list: a copy of the header, undecoded words, the block-list
/// offset and the bytes before the list (the name-table offset when they are one word).
class ViInfoSubheader {
  ViInfoSubheader({
    required this.headerCopy,
    required this.reservedA,
    required this.blockListRel,
    required this.reservedB,
  });

  final ViHeader headerCopy;

  /// The 12 bytes at 32; the third word is a marker, roles TODO.
  final Uint8List reservedA;

  /// Offset of the block list within the info area.
  final int blockListRel;

  /// The bytes between offset 48 and the block list.
  final Uint8List reservedB;

  int? get reservedAMarker => reservedA.length >= 12 ? ByteData.sublistView(reservedA).getUint32(8) : null;

  int? get nameTableRel => reservedB.length == 4 ? ByteData.sublistView(reservedB).getUint32(0) : null;

  factory ViInfoSubheader.parse(Uint8List infoArea) {
    if (infoArea.length < 0x30) throw ViFormatException('info area too small for a subheader');
    final view = ByteData.sublistView(infoArea);
    final blockListRel = view.getUint32(0x2c);
    if (blockListRel < 0x30 || blockListRel > infoArea.length) {
      throw ViFormatException('implausible blockListRel $blockListRel');
    }
    return ViInfoSubheader(
      headerCopy: ViHeader.parse(Uint8List.sublistView(infoArea, 0, ViHeader.byteSize)),
      reservedA: Uint8List.fromList(infoArea.sublist(32, 0x2c)),
      blockListRel: blockListRel,
      reservedB: Uint8List.fromList(infoArea.sublist(0x30, blockListRel)),
    );
  }

  Uint8List serialize() {
    final blr = ByteData(4)..setUint32(0, blockListRel);
    return (BytesBuilder()
          ..add(headerCopy.serialize())
          ..add(reservedA)
          ..add(blr.buffer.asUint8List())
          ..add(reservedB))
        .toBytes();
  }
}

/// One block: its tag, its section count minus one, and the offset of its descriptors counted
/// from `blockListRel`.
class ViBlockListEntry {
  ViBlockListEntry({required this.tagBytes, required this.sectionCountMinus1, required this.descRel});

  final Uint8List tagBytes;

  final int sectionCountMinus1;

  final int descRel;

  String get tag => String.fromCharCodes(tagBytes);

  static const int byteSize = 12;

  factory ViBlockListEntry.parse(Uint8List info, int at) {
    final view = ByteData.sublistView(info);
    return ViBlockListEntry(
      tagBytes: Uint8List.fromList(info.sublist(at, at + 4)),
      sectionCountMinus1: view.getUint32(at + 4),
      descRel: view.getUint32(at + 8),
    );
  }

  void writeInto(ByteData view, Uint8List out, int at) {
    out.setRange(at, at + 4, tagBytes);
    view
      ..setUint32(at + 4, sectionCountMinus1)
      ..setUint32(at + 8, descRel);
  }
}

/// The block list. The stored count is one less than the entries present; the last entry is
/// absent from [entries] when it does not fit the info area or its tag is not printable.
class ViBlockList {
  ViBlockList({required this.storedCount, required this.entries});

  final int storedCount;

  final List<ViBlockListEntry> entries;

  int get byteLength => 4 + entries.length * ViBlockListEntry.byteSize;

  factory ViBlockList.parse(Uint8List infoArea, int blockListRel) {
    if (blockListRel + 4 > infoArea.length) throw ViFormatException('block list out of range');
    final view = ByteData.sublistView(infoArea);
    final count = view.getUint32(blockListRel);
    if (count > _maxPlausibleBlockCount) throw ViFormatException('implausible block count $count');
    final end = blockListRel + 4 + count * ViBlockListEntry.byteSize;
    if (end > infoArea.length) throw ViFormatException('block list entries out of range');
    final hasLast = end + ViBlockListEntry.byteSize <= infoArea.length && _printableTagAt(infoArea, end);
    return ViBlockList(
      storedCount: count,
      entries: [
        for (var i = 0; i < count + (hasLast ? 1 : 0); i++)
          ViBlockListEntry.parse(infoArea, blockListRel + 4 + i * ViBlockListEntry.byteSize),
      ],
    );
  }

  static bool _printableTagAt(Uint8List infoArea, int at) {
    for (var i = at; i < at + 4; i++) {
      if (infoArea[i] < 0x20 || infoArea[i] >= 0x7f) return false;
    }
    return true;
  }

  Uint8List serialize() {
    final out = Uint8List(byteLength);
    final view = ByteData.sublistView(out);
    view.setUint32(0, storedCount);
    for (var i = 0; i < entries.length; i++) {
      entries[i].writeInto(view, out, 4 + i * ViBlockListEntry.byteSize);
    }
    return out;
  }
}

/// One section's 20-byte descriptor.
class ViSectionDescriptor {
  ViSectionDescriptor({
    required this.sectionId,
    required this.nameOffset,
    required this.word8,
    required this.secRel,
    required this.word16,
  });

  /// The section's id within its block, ascending along the block's descriptors.
  final int sectionId;

  /// Offset of the section's name within the name table, [unnamed] without one.
  final int nameOffset;

  /// TODO: not decoded.
  final int word8;

  /// Offset of the section's length word within the data area.
  final int secRel;

  /// TODO: not decoded.
  final int word16;

  static const int byteSize = 20;

  static const int unnamed = 0xFFFFFFFF;

  bool get isNamed => nameOffset != unnamed;

  factory ViSectionDescriptor.parse(Uint8List info, int at) {
    if (at < 0 || at + byteSize > info.length) throw ViFormatException('descriptor out of range at $at');
    final view = ByteData.sublistView(info);
    return ViSectionDescriptor(
      sectionId: view.getInt32(at),
      nameOffset: view.getUint32(at + 4),
      word8: view.getUint32(at + 8),
      secRel: view.getUint32(at + 12),
      word16: view.getUint32(at + 16),
    );
  }

  ViSectionDescriptor withSecRel(int secRel) => ViSectionDescriptor(
    sectionId: sectionId,
    nameOffset: nameOffset,
    word8: word8,
    secRel: secRel,
    word16: word16,
  );

  Uint8List serialize() {
    final out = Uint8List(byteSize);
    ByteData.sublistView(out)
      ..setInt32(0, sectionId)
      ..setUint32(4, nameOffset)
      ..setUint32(8, word8)
      ..setUint32(12, secRel)
      ..setUint32(16, word16);
    return out;
  }
}

/// The bytes after the descriptors: the sections' names as Pascal strings, each at the
/// [ViSectionDescriptor.nameOffset] of the section it names.
class ViNameTable {
  ViNameTable(this.bytes);

  final Uint8List bytes;

  /// The name at [offset], or null when no Pascal string fits there.
  String? nameAt(int offset) {
    if (offset < 0 || offset >= bytes.length) return null;
    final end = offset + 1 + bytes[offset];
    return end > bytes.length ? null : String.fromCharCodes(bytes, offset + 1, end);
  }

  Uint8List serialize() => bytes;
}

/// The parsed info area; [descriptors] is empty, and [nameTable] holds every byte after the
/// block list, when the descriptor runs do not sit cleanly between the block list and the name
/// table.
class ViInfoArea {
  ViInfoArea({required this.subheader, required this.blockList, required this.descriptors, required this.nameTable});

  final ViInfoSubheader subheader;
  final ViBlockList blockList;

  final List<ViSectionDescriptor> descriptors;

  final ViNameTable nameTable;

  Uint8List get rest =>
      (BytesBuilder()
            ..add(_descriptorBytes())
            ..add(nameTable.serialize()))
          .toBytes();

  Uint8List _descriptorBytes() => Uint8List.fromList([for (final descriptor in descriptors) ...descriptor.serialize()]);

  /// The name of [descriptor]'s section, or null when it has none.
  String? nameOf(ViSectionDescriptor descriptor) => descriptor.isNamed ? nameTable.nameAt(descriptor.nameOffset) : null;

  static ({int start, int end})? _cleanDescriptorRun(
    Uint8List infoArea,
    ViBlockList blockList,
    int blockListRel,
    int restStart,
    int? nameTableRel,
  ) {
    final maxRecords = infoArea.length ~/ ViSectionDescriptor.byteSize;
    var minStart = infoArea.length, maxEnd = 0, descriptorReads = 0;
    for (final entry in blockList.entries) {
      final sectionCount = entry.sectionCountMinus1 + 1;
      for (var sectionIndex = 0; sectionIndex < sectionCount && sectionIndex <= maxRecords; sectionIndex++) {
        final dpos = blockListRel + entry.descRel + sectionIndex * ViSectionDescriptor.byteSize;
        if (dpos + ViSectionDescriptor.byteSize > infoArea.length) return null;
        if (++descriptorReads > maxRecords) return null;
        if (dpos < minStart) minStart = dpos;
        if (dpos + ViSectionDescriptor.byteSize > maxEnd) maxEnd = dpos + ViSectionDescriptor.byteSize;
      }
    }
    if (maxEnd > minStart &&
        minStart == restStart &&
        maxEnd - minStart == descriptorReads * ViSectionDescriptor.byteSize &&
        (nameTableRel == null || nameTableRel == maxEnd)) {
      return (start: minStart, end: maxEnd);
    }
    return null;
  }

  factory ViInfoArea.parse(Uint8List infoArea) {
    final subheader = ViInfoSubheader.parse(infoArea);
    final blockList = ViBlockList.parse(infoArea, subheader.blockListRel);
    final restStart = subheader.blockListRel + blockList.byteLength;
    final run = _cleanDescriptorRun(infoArea, blockList, subheader.blockListRel, restStart, subheader.nameTableRel);
    return ViInfoArea(
      subheader: subheader,
      blockList: blockList,
      descriptors: [
        if (run != null)
          for (var at = run.start; at < run.end; at += ViSectionDescriptor.byteSize)
            ViSectionDescriptor.parse(infoArea, at),
      ],
      nameTable: ViNameTable(Uint8List.fromList(infoArea.sublist(run?.end ?? restStart))),
    );
  }

  ViInfoArea withRemappedSecRels(Map<int, int> newSecRelByOld) {
    if (newSecRelByOld.isEmpty) return this;
    final accounted = {for (final descriptor in descriptors) descriptor.secRel};
    for (final MapEntry(key: oldSecRel, value: newSecRel) in newSecRelByOld.entries) {
      if (newSecRel != oldSecRel && !accounted.contains(oldSecRel)) {
        throw ViFormatException('section at $oldSecRel moved to $newSecRel but no descriptor accounts for it');
      }
    }
    return ViInfoArea(
      subheader: subheader,
      blockList: blockList,
      descriptors: [
        for (final descriptor in descriptors)
          if (newSecRelByOld[descriptor.secRel] case final newSecRel?) descriptor.withSecRel(newSecRel) else descriptor,
      ],
      nameTable: nameTable,
    );
  }

  Uint8List serialize() =>
      (BytesBuilder()
            ..add(subheader.serialize())
            ..add(blockList.serialize())
            ..add(rest))
          .toBytes();
}

/// The three byte regions of a file, parsed on demand; [toBytes] re-emits them unchanged.
class ViContainer {
  ViContainer({required this.header, required this.dataArea, required this.infoArea});

  final Uint8List header;

  final Uint8List dataArea;

  final Uint8List infoArea;

  ViHeader get parsedHeader => ViHeader.parse(header);

  ViInfoSubheader get parsedInfoSubheader => ViInfoSubheader.parse(infoArea);

  ViBlockList get parsedBlockList => ViBlockList.parse(infoArea, parsedInfoSubheader.blockListRel);

  ViInfoArea get parsedInfoArea => ViInfoArea.parse(infoArea);

  Uint8List serialize() => _concat3(parsedHeader.serialize(), dataArea, parsedInfoArea.serialize());

  factory ViContainer.parse(Uint8List bytes) {
    if (bytes.length < 32) throw ViFormatException('too small to be an RSRC file');
    ViHeader._requireRsrcMagic(bytes);
    final view = ByteData.sublistView(bytes);
    final infoOffset = view.getUint32(16);
    final dataOffset = view.getUint32(24);
    if (dataOffset < 32 || dataOffset > infoOffset || infoOffset > bytes.length) {
      throw ViFormatException(
        'unexpected region order (dataOffset=$dataOffset, infoOffset=$infoOffset, len=${bytes.length})',
      );
    }
    return ViContainer(
      header: Uint8List.sublistView(bytes, 0, dataOffset),
      dataArea: Uint8List.sublistView(bytes, dataOffset, infoOffset),
      infoArea: Uint8List.sublistView(bytes, infoOffset, bytes.length),
    );
  }

  Uint8List toBytes() => _concat3(header, dataArea, infoArea);
}

/// An editable VI: the header, the data area as gaps and sections, and the info area.
/// [serialize] re-emits the file, remapping every section's `secRel` after an edit.
class ViVi {
  ViVi({required this.header, required this.dataSegments, required this.infoArea});

  final ViHeader header;
  final List<ViDataSegment> dataSegments;
  final ViInfoArea infoArea;

  factory ViVi.parse(Uint8List bytes) {
    final container = ViContainer.parse(bytes);
    return ViVi(
      header: ViHeader.parse(container.header),
      dataSegments: ViExport.decomposeDataArea(bytes),
      infoArea: ViInfoArea.parse(container.infoArea),
    );
  }

  /// The name at the start of the name table: the VI's own.
  String? get name => infoArea.descriptors.isEmpty ? null : infoArea.nameTable.nameAt(0);

  Iterable<ViSectionData> get sections => dataSegments.whereType<ViSectionData>();

  ViVi withSectionEdited({required int secRel, required Uint8List newPayload}) =>
      ViVi.parse(ViExport.editSection(serialize(), secRel: secRel, newPayload: newPayload));

  /// The file with the sections at [payloadBySecRel]'s keys carrying those payloads. The gaps
  /// between sections are kept until a section changes length; from there each section is
  /// preceded by the zero padding that keeps it four-byte aligned.
  ViVi withSectionPayloads(Map<int, Uint8List> payloadBySecRel) {
    final segments = <ViDataSegment>[];
    var pos = 0, shifted = false;
    for (final segment in dataSegments) {
      switch (segment) {
        case ViGap(:final bytes):
          if (shifted) continue;
          segments.add(segment);
          pos += bytes.length;
        case ViSectionData(:final secRel, :final payload):
          if (shifted && pos & 3 != 0) {
            final pad = Uint8List((4 - (pos & 3)) & 3);
            segments.add(ViGap(pad));
            pos += pad.length;
          }
          final edited = payloadBySecRel[secRel] ?? payload;
          if (edited.length != payload.length) shifted = true;
          segments.add(ViSectionData(secRel: secRel, payload: edited));
          pos += 4 + edited.length;
      }
    }
    return ViVi(header: header, dataSegments: segments, infoArea: infoArea);
  }

  Uint8List serialize() {
    final data = ViExport.rebuildDataArea(dataSegments);
    final newSecRelByOld = <int, int>{};
    var pos = 0;
    for (final segment in dataSegments) {
      switch (segment) {
        case ViGap(:final bytes):
          pos += bytes.length;
        case ViSectionData(:final secRel, :final payload):
          newSecRelByOld[secRel] = pos;
          pos += 4 + payload.length;
      }
    }
    return _concat3(
      header.withDataSize(data.length).serialize(),
      data,
      infoArea.withRemappedSecRels(newSecRelByOld).serialize(),
    );
  }
}

/// One run of the data area: either a section or the bytes between sections.
sealed class ViDataSegment {
  const ViDataSegment();
}

/// Bytes of the data area no section descriptor accounts for.
class ViGap extends ViDataSegment {
  const ViGap(this.bytes);
  final Uint8List bytes;
}

/// A section's payload at [secRel] (its length word is re-emitted by [ViExport.rebuildDataArea]).
class ViSectionData extends ViDataSegment {
  const ViSectionData({required this.secRel, required this.payload});
  final int secRel;
  final Uint8List payload;
}

bool _listEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Uint8List _concat3(Uint8List a, Uint8List b, Uint8List c) {
  final out = Uint8List(a.length + b.length + c.length);
  out
    ..setRange(0, a.length, a)
    ..setRange(a.length, a.length + b.length, b)
    ..setRange(a.length + b.length, out.length, c);
  return out;
}

/// Decomposes and rebuilds the data area, and edits one section's payload.
abstract final class ViExport {
  static List<ViDataSegment> decomposeDataArea(Uint8List viBytes) {
    final container = ViContainer.parse(viBytes);
    final data = container.dataArea;
    final bd = ByteData.sublistView(data);
    final secRels = <int>{for (final section in readViSections(viBytes)) section.dataOffset}.toList()..sort();
    final segs = <ViDataSegment>[];
    var pos = 0;
    for (final secRel in secRels) {
      if (secRel < pos || secRel + 4 > data.length) continue;
      if (secRel > pos) segs.add(ViGap(Uint8List.sublistView(data, pos, secRel)));
      final len = bd.getUint32(secRel);
      final end = secRel + 4 + len;
      if (end > data.length) {
        segs.add(ViGap(Uint8List.sublistView(data, secRel)));
        pos = data.length;
        break;
      }
      segs.add(ViSectionData(secRel: secRel, payload: Uint8List.sublistView(data, secRel + 4, end)));
      pos = end;
    }
    if (pos < data.length) segs.add(ViGap(Uint8List.sublistView(data, pos)));
    return segs;
  }

  static Uint8List rebuildDataArea(List<ViDataSegment> segments) {
    final out = BytesBuilder();
    for (final segment in segments) {
      switch (segment) {
        case ViGap(:final bytes):
          out.add(bytes);
        case ViSectionData(:final payload):
          final prefix = ByteData(4)..setUint32(0, payload.length);
          out
            ..add(prefix.buffer.asUint8List())
            ..add(payload);
      }
    }
    return out.toBytes();
  }

  static Uint8List editSection(Uint8List viBytes, {required int secRel, required Uint8List newPayload}) {
    final container = ViContainer.parse(viBytes);
    final segs = decomposeDataArea(viBytes);
    if (!_listEquals(rebuildDataArea(segs), container.dataArea)) {
      throw ViFormatException('data area does not cleanly decompose; refusing to edit');
    }
    if (!segs.whereType<ViSectionData>().any((s) => s.secRel == secRel)) {
      throw ViFormatException('no section at secRel $secRel to edit');
    }
    final newSegs = [
      for (final segment in segs)
        if (segment is ViSectionData && segment.secRel == secRel)
          ViSectionData(secRel: secRel, payload: newPayload)
        else
          segment,
    ];
    return ViVi(
      header: ViHeader.parse(container.header),
      dataSegments: newSegs,
      infoArea: ViInfoArea.parse(container.infoArea),
    ).serialize();
  }
}
