/// The pure-Dart producer of a document's container tables: the header, the block list, the
/// sections of both namespaces and their inflated payloads. [produceHeaps] then fills the heap
/// tables.
library;

import 'dart:typed_data';

import '../block_tag.dart';
import '../decode.dart';
import '../generated/doc_tables.dart';
import '../viparse.dart' show ViFormatException;
import 'produce_heap.dart';

/// The fixed offsets and sizes of the RSRC header and info area.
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

  /// The descriptor word of each [SectionSpace].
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

/// A growing run of bytes; [add] returns where the bytes went.
final class ByteArena {
  Uint8List _bytes = Uint8List(0);

  int length = 0;

  void _reserve(int extra) {
    if (length + extra <= _bytes.length) return;
    final capacity = (length + extra) * 2 < 256 ? 256 : (length + extra) * 2;
    _bytes = Uint8List(capacity)..setRange(0, length, _bytes);
  }

  int add(Uint8List source, [int start = 0, int? end]) {
    final at = length, count = (end ?? source.length) - start;
    _reserve(count);
    _bytes.setRange(at, at + count, source, start);
    length = at + count;
    return at;
  }

  void addByte(int byte) {
    _reserve(1);
    _bytes[length++] = byte;
  }

  Uint8List take() => Uint8List.sublistView(_bytes, 0, length);
}

/// Parses [bytes] into a document's tables; throws [ViFormatException] when they do not hold
/// an RSRC header and block list. [heaps] false leaves the heap tables empty.
DocTables produceDoc(Uint8List bytes, {bool heaps = true}) {
  final t = DocTables(bytes);
  final view = ByteData.sublistView(bytes);
  final length = bytes.length;
  if (length < RsrcLayout.headerSize) throw ViFormatException('too small to be an RSRC file');
  RsrcLayout.requireMagic(bytes);
  final infoOffset = view.getUint32(RsrcLayout.infoOffset);
  final dataOffset = view.getUint32(RsrcLayout.dataOffset);
  final dataSize = view.getUint32(RsrcLayout.dataSize);
  if (infoOffset + RsrcLayout.viNameOffset > length) {
    throw ViFormatException('info section offset $infoOffset out of range');
  }
  final countPos = infoOffset + view.getUint32(infoOffset + RsrcLayout.blockListRel);
  if (countPos + 4 > length) throw ViFormatException('truncated u32 at $countPos');
  final count = view.getUint32(countPos);
  if (count > RsrcLayout.maxBlockCount) throw ViFormatException('implausible block count $count');

  final blocks = t.block;
  for (
    var i = 0, entry = countPos + 4;
    i <= count && entry + RsrcLayout.blockEntrySize <= length;
    i++, entry += RsrcLayout.blockEntrySize
  ) {
    final row = blocks.add();
    blocks.tag[row] = view.getUint32(entry);
    blocks.sectionCountMinus1[row] = view.getUint32(entry + 4);
    blocks.descRel[row] = view.getUint32(entry + 8);
  }

  final sections = t.section;
  final descBase = countPos + RsrcLayout.descriptorsAfterBlockList;
  var ownSections = 0;
  for (final space in SectionSpace.values) {
    for (var block = 0; block < blocks.length; block++) {
      final finalEntry = block == count;
      if (finalEntry && space != SectionSpace.own) continue;
      final entry = countPos + 4 + block * RsrcLayout.blockEntrySize;
      if (!allPrintable(bytes, entry, entry + 4)) continue;
      final sectionCount = blocks.sectionCountMinus1[block] + 1;
      final descriptorEnd = finalEntry ? RsrcLayout.nameTableHeaderSize : RsrcLayout.descriptorSize;
      for (var index = 0; index < sectionCount; index++) {
        final at = descBase + blocks.descRel[block] + index * RsrcLayout.descriptorSize;
        if (at + descriptorEnd > length) break;
        if (!finalEntry && view.getUint32(at + RsrcLayout.descriptorSpace) != RsrcLayout.spaceWords[space.index]) {
          continue;
        }
        final secRel = view.getUint32(at + RsrcLayout.descriptorSecRel);
        final pos = dataOffset + secRel;
        if (pos + 4 > length) continue;
        final stored = view.getUint32(pos);
        if (stored > dataSize || pos + 4 + stored > length) continue;
        final row = sections.add();
        sections.tag[row] = blocks.tag[block];
        sections.index[row] = index;
        sections.space[row] = space.index;
        sections.secRel[row] = secRel;
        sections.storedAt[row] = pos + 4;
        sections.storedLen[row] = stored;
      }
    }
    if (space == SectionSpace.own) ownSections = sections.length;
  }

  final container = t.container;
  container.add();
  container.formatVersion[0] = view.getUint16(RsrcLayout.formatVersion);
  container.fileType[0] = view.getUint32(RsrcLayout.fileType);
  container.creator[0] = view.getUint32(RsrcLayout.creator);
  container.infoOffset[0] = infoOffset;
  container.infoSize[0] = view.getUint32(RsrcLayout.infoSize);
  container.dataOffset[0] = dataOffset;
  container.dataSize[0] = dataSize;
  container.ownSections[0] = ownSections;
  final name = _viName(bytes, view, infoOffset);
  if (name != null) {
    container.nameAt[0] = name + 1;
    container.nameLen[0] = bytes[name];
  }
  _inflate(t);
  if (heaps) produceHeaps(t);
  return t;
}

/// Where the VI name's Pascal string starts: at the info area's name offset when a printable
/// string sits there, else the last printable Pascal string that ends the file.
int? _viName(Uint8List bytes, ByteData view, int infoOffset) {
  if (infoOffset + RsrcLayout.minNameOffset <= bytes.length) {
    final rel = view.getUint32(infoOffset + RsrcLayout.viNameOffset);
    final at = infoOffset + rel;
    if (rel >= RsrcLayout.minNameOffset && at < bytes.length) {
      final len = bytes[at];
      if (len > 0 && at + 1 + len <= bytes.length && allPrintable(bytes, at + 1, at + 1 + len)) return at;
    }
  }
  return trailingPascalStart(bytes);
}

/// Where the longest printable Pascal string that ends [bytes] starts.
int? trailingPascalStart(Uint8List bytes) {
  final maxLen = (bytes.length - 1).clamp(0, 255);
  for (var len = maxLen; len >= 1; len--) {
    final at = bytes.length - 1 - len;
    if (bytes[at] == len && allPrintable(bytes, at + 1, bytes.length)) return at;
  }
  return null;
}

void _inflate(DocTables t) {
  final sections = t.section;
  final inflated = List<Uint8List?>.filled(sections.length, null);
  var total = 0;
  for (var row = 0; row < sections.length; row++) {
    final at = sections.storedAt[row], len = sections.storedLen[row];
    final out = inflated[row] = inflateHeapPayload(Uint8List.sublistView(t.file, at, at + len));
    sections.bodyAt[row] = out == null ? at : total;
    sections.bodyLen[row] = out == null ? len : out.length;
    if (out == null) continue;
    sections.compressed[row] = 1;
    total += out.length;
  }
  if (total == 0) return;
  final arena = t.inflated = Uint8List(total);
  for (var row = 0; row < sections.length; row++) {
    if (inflated[row] case final out?) arena.setRange(sections.bodyAt[row], sections.bodyAt[row] + out.length, out);
  }
}

/// One section outside a file: its stored payload and, when [compressed], the payload it
/// inflates to.
typedef LooseSection = ({String tag, int index, int secRel, Uint8List stored, Uint8List bytes, bool compressed});

/// The tables of a document over [loose] sections, all in the own namespace, with no container.
DocTables produceLoose(List<LooseSection> loose, {bool heaps = true}) {
  final file = ByteArena(), inflated = ByteArena();
  final storedAt = [for (final section in loose) file.add(section.stored)];
  final bodyAt = [
    for (final (i, section) in loose.indexed) section.compressed ? inflated.add(section.bytes) : storedAt[i],
  ];
  final t = DocTables(file.take())..inflated = inflated.take();
  final sections = t.section;
  for (final (i, section) in loose.indexed) {
    final row = sections.add();
    sections.tag[row] = fourCcWord(section.tag);
    sections.index[row] = section.index;
    sections.secRel[row] = section.secRel;
    sections.storedAt[row] = storedAt[i];
    sections.storedLen[row] = section.stored.length;
    sections.bodyAt[row] = bodyAt[i];
    sections.bodyLen[row] = section.bytes.length;
    sections.compressed[row] = section.compressed ? 1 : 0;
  }
  if (heaps) produceHeaps(t);
  return t;
}

/// The `BDHb` and `FPHb` tags as section-table words, by [HeapKind].
final List<int> heapTagWords = [fourCcWord(BlockTag.bdhb.tag), fourCcWord(BlockTag.fphb.tag)];

/// A four-character tag as its big-endian word.
int fourCcWord(String tag) {
  if (tag.length != 4) throw ArgumentError.value(tag, 'tag', 'not four characters');
  return tag.codeUnitAt(0) << 24 | tag.codeUnitAt(1) << 16 | tag.codeUnitAt(2) << 8 | tag.codeUnitAt(3);
}

/// The four characters of a big-endian tag word.
String fourCcText(int word) => String.fromCharCodes([word >> 24, word >> 16 & 0xff, word >> 8 & 0xff, word & 0xff]);
