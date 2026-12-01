library;

import 'dart:typed_data';

import 'block_tag.dart';
import 'block_writer.dart';
import 'blocks/DFDS_default_data_space.dart' show DfdsContext, dataSpaceContexts;
import 'blocks/PICT_picture.dart';
import 'blocks/vers_version.dart';
import 'container.dart';
import 'doc/native_doc.dart' show ImageAccounting, accountImageNative;
import 'doc/vi_doc.dart';
import 'generated/block_views.dart';
import 'generated/doc_tables.dart' show BlockFault;
import 'heap/heap_writer.dart' show attributeHeapBody;
import 'viparse.dart' show ViFormatException;

/// Where every byte of a file goes when the writer re-emits it: bytes emitted from a typed
/// model versus bytes copied verbatim, by region.
class WriterAttribution {
  WriterAttribution({
    required this.fileLength,
    required this.byteExact,
    required this.headerBytes,
    required this.infoStructBytes,
    required this.sectionPrefixBytes,
    required this.typedPayloadBytes,
    required this.alignPadBytes,
    required this.infoRawBytes,
    required this.gapBytes,
    required this.compressedPayloadBytes,
    required this.untypedPayloadBytes,
    required this.inflatedContentBytes,
    required this.heapModelBytes,
    required this.heapCopiedBytes,
    required this.heapModelBugs,
    required this.imageCompressedBytes,
    required this.imageInflatedBytes,
    required this.imageInflatedModelBytes,
    required this.imageInflatedCopiedBytes,
  });

  final int fileLength;

  /// Whether re-emitting the file reproduces it byte for byte.
  final bool byteExact;

  final int headerBytes;

  final int infoStructBytes;

  final int sectionPrefixBytes;

  final int typedPayloadBytes;

  final int alignPadBytes;

  final int infoRawBytes;

  final int gapBytes;

  final int compressedPayloadBytes;

  final int untypedPayloadBytes;

  final int inflatedContentBytes;

  final int heapModelBytes;

  final int heapCopiedBytes;

  final int heapModelBugs;

  final int imageCompressedBytes;

  final int imageInflatedBytes;

  final int imageInflatedModelBytes;

  final int imageInflatedCopiedBytes;

  int get modelBytes => headerBytes + infoStructBytes + sectionPrefixBytes + typedPayloadBytes + alignPadBytes;

  int get copiedBytes => infoRawBytes + gapBytes + compressedPayloadBytes + untypedPayloadBytes;

  int get contentTotalBytes =>
      fileLength - compressedPayloadBytes + inflatedContentBytes - imageCompressedBytes + imageInflatedBytes;

  int get contentModelBytes => modelBytes + heapModelBytes + imageInflatedModelBytes;

  int get contentCopiedBytes =>
      copiedBytes - compressedPayloadBytes + heapCopiedBytes - imageCompressedBytes + imageInflatedCopiedBytes;
}

const int _maxEmbedDepth = 8;

ViVersionWord? _versionOf(ViDoc doc) {
  final vers = doc.sections.where((section) => section.tag == BlockTag.vers.tag).firstOrNull;
  try {
    return vers == null ? null : ViVersBlock.ofSection(vers).versionWord;
  } on ViFormatException {
    return null;
  }
}

WriterAttribution attributeVi(Uint8List bytes, {int depth = 0}) {
  final info = ViInfoLayout.parse(bytes);
  final doc = ViDoc.parse(bytes, heaps: false);

  final sections = doc.sections;
  final sectionBySecRel = <int, ViSection>{for (final section in sections) section.secRel: section};

  final dfdsContexts = dataSpaceContexts(sections);
  DfdsContext? dfdsContextFor(int secRel) => dfdsContexts[sectionBySecRel[secRel]?.index];
  final version = _versionOf(doc);

  var header = 32;
  final namesAreTyped = info.descriptorCount != 0;
  var infoStruct =
      32 +
      4 +
      info.blockListLength +
      RsrcLayout.descriptorSize * info.descriptorCount +
      (namesAreTyped ? info.nameTable.length : 0);
  var infoRaw = info.reservedA.length + info.reservedB.length + (namesAreTyped ? 0 : info.nameTable.length);
  var sectionPrefix = 0, typedPayload = 0, alignPad = 0, gaps = 0, compressed = 0, untyped = 0;
  var inflatedContent = 0, heapModel = 0, heapCopied = 0, heapBugs = 0;
  var imageCompressed = 0, imageInflated = 0, imageInflatedModel = 0, imageInflatedCopied = 0;

  var dataPos = 0;
  final segs = doc.dataSegments;
  for (var i = 0; i < segs.length; i++) {
    final seg = segs[i];
    switch (seg) {
      case ViGap(:final bytes):
        final hasNextSection = i + 1 < segs.length && segs[i + 1] is ViSectionData;
        if (_isDerivableAlignPad(bytes, dataPos, hasNextSection)) {
          alignPad += bytes.length;
        } else {
          gaps += bytes.length;
        }
        dataPos += bytes.length;
      case ViSectionData(:final secRel, bytes: final payload):
        dataPos += 4 + payload.length;
        sectionPrefix += 4;
        final section = sectionBySecRel[secRel];
        final tag = section?.tag;
        final inflated = section != null && section.compressed ? section.bytes : null;
        final sub = tag == 'VINS' && depth < _maxEmbedDepth ? _attributeEmbedded(payload, depth + 1) : null;
        if (sub != null) {
          header += sub.headerBytes;
          infoStruct += sub.infoStructBytes;
          infoRaw += sub.infoRawBytes;
          sectionPrefix += sub.sectionPrefixBytes;
          typedPayload += sub.typedPayloadBytes;
          alignPad += sub.alignPadBytes;
          gaps += sub.gapBytes;
          compressed += sub.compressedPayloadBytes;
          untyped += sub.untypedPayloadBytes;
          inflatedContent += sub.inflatedContentBytes;
          heapModel += sub.heapModelBytes;
          heapCopied += sub.heapCopiedBytes;
          heapBugs += sub.heapModelBugs;
          imageCompressed += sub.imageCompressedBytes;
          imageInflated += sub.imageInflatedBytes;
          imageInflatedModel += sub.imageInflatedModelBytes;
          imageInflatedCopied += sub.imageInflatedCopiedBytes;
        } else {
          final enveloped = inflated != null && (BlockTag.of(tag!)?.isEnveloped ?? false);
          final modeled = section == null || enveloped || tag == 'VINS' && _isRsrc(payload)
              ? null
              : section.compressed
              ? serializeBlockPayload(section.tag, payload, version: version)
              : serializeSection(section);
          final image = tag == null ? null : imageAccounting(tag, payload);
          final meta = tag == null ? null : metafileFrame(tag, payload);
          if (modeled != null) {
            typedPayload += payload.length;
          } else if (meta != null) {
            typedPayload += meta.modelBytes;
            untyped += meta.copiedBytes;
          } else if (image != null) {
            typedPayload += image.modelBytes;
            untyped += image.copiedBytes;
            imageCompressed += image.compressedContentBytes;
            imageInflated += image.inflatedContentBytes;
            imageInflatedModel += image.inflatedContentBytes;
          } else if (inflated != null) {
            compressed += payload.length;
            final res = attributeHeapBody(inflated, tag, tag == 'DFDS' ? dfdsContextFor(secRel) : null, version);
            inflatedContent += inflated.length;
            heapModel += res.modelBytes;
            heapCopied += res.copiedBytes;
            heapBugs += res.modelBugs;
          } else {
            untyped += payload.length;
          }
        }
    }
  }

  final attribution = WriterAttribution(
    fileLength: bytes.length,
    byteExact: _eq(doc.emit(), bytes),
    headerBytes: header,
    infoStructBytes: infoStruct,
    sectionPrefixBytes: sectionPrefix,
    typedPayloadBytes: typedPayload,
    alignPadBytes: alignPad,
    infoRawBytes: infoRaw,
    gapBytes: gaps,
    compressedPayloadBytes: compressed,
    untypedPayloadBytes: untyped,
    inflatedContentBytes: inflatedContent,
    heapModelBytes: heapModel,
    heapCopiedBytes: heapCopied,
    heapModelBugs: heapBugs,
    imageCompressedBytes: imageCompressed,
    imageInflatedBytes: imageInflated,
    imageInflatedModelBytes: imageInflatedModel,
    imageInflatedCopiedBytes: imageInflatedCopied,
  );
  return attribution;
}

bool _isRsrc(Uint8List payload) =>
    payload.length >= 4 && payload[0] == 0x52 && payload[1] == 0x53 && payload[2] == 0x52 && payload[3] == 0x43;

WriterAttribution? _attributeEmbedded(Uint8List payload, int depth) {
  if (!_isRsrc(payload)) return null;
  try {
    final sub = attributeVi(payload, depth: depth);
    return sub.byteExact ? sub : null;
  } catch (_) {
    return null;
  }
}

bool _isDerivableAlignPad(Uint8List gap, int gapStart, bool hasNextSection) {
  if (!hasNextSection) return false;
  final need = (4 - (gapStart & 3)) & 3;
  if (need == 0 || gap.length != need) return false;
  for (var i = 0; i < gap.length; i++) {
    if (gap[i] != 0) return false;
  }
  return true;
}

bool _eq(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Byte accounting of a picture block, or null for any other tag.
ImageAccounting? imageAccounting(String tag, Uint8List payload) {
  final blockTag = BlockTag.of(tag);
  if (blockTag != BlockTag.mngi && blockTag != BlockTag.dsim) return null;
  final counted = accountImageNative(fourCcWord(tag), payload);
  if (counted.fault != BlockFault.none) throw ViFormatException('$tag: ${counted.fault.name}');
  return counted;
}

/// Byte accounting of a metafile block, or null for any other tag.
ViMetafileFrame? metafileFrame(String tag, Uint8List payload) => switch (BlockTag.of(tag)) {
  BlockTag.pict => ViPictPicture(payload).frame,
  BlockTag.wemf => _emfFrame(ViEmfMetafile(payload)),
  _ => null,
};

ViMetafileFrame _emfFrame(ViEmfMetafile metafile) {
  final records = metafile.records;
  final copied = records.fold(metafile.headerRest.length, (sum, record) => sum + record.parameters.length);
  return ViMetafileFrame(
    modelBytes: metafile.view.lengthInBytes - copied,
    copiedBytes: copied,
    elementCount: 1 + records.length,
  );
}
