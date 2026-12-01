library;

import 'dart:typed_data';

import 'doc/native_doc.dart' show accountNative;
import 'doc/vi_doc.dart';
import 'generated/doc_tables.dart' show AccountKey;

/// Where every byte of a file goes and how much of it a decoder accounts for, as `lw_account`
/// counts it: see [AccountKey] for what each count holds.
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
    required this.imageCompressedBytes,
    required this.imageInflatedBytes,
  });

  /// [AccountKey.file].
  final int fileLength;

  /// Whether re-emitting the file reproduces it byte for byte.
  final bool byteExact;

  /// [AccountKey.header].
  final int headerBytes;

  /// [AccountKey.info].
  final int infoStructBytes;

  /// [AccountKey.sectionLengths].
  final int sectionPrefixBytes;

  /// [AccountKey.decoded].
  final int typedPayloadBytes;

  /// [AccountKey.alignment].
  final int alignPadBytes;

  /// [AccountKey.infoRetained].
  final int infoRawBytes;

  /// [AccountKey.gaps].
  final int gapBytes;

  /// [AccountKey.compressed].
  final int compressedPayloadBytes;

  /// [AccountKey.undecoded].
  final int untypedPayloadBytes;

  /// [AccountKey.inflated].
  final int inflatedContentBytes;

  /// [AccountKey.inflatedDecoded].
  final int heapModelBytes;

  /// [AccountKey.inflatedUndecoded].
  final int heapCopiedBytes;

  /// [AccountKey.imageCompressed].
  final int imageCompressedBytes;

  /// [AccountKey.imageInflated].
  final int imageInflatedBytes;

  int get modelBytes => headerBytes + infoStructBytes + sectionPrefixBytes + typedPayloadBytes + alignPadBytes;

  int get copiedBytes => infoRawBytes + gapBytes + compressedPayloadBytes + untypedPayloadBytes;

  int get contentTotalBytes =>
      fileLength - compressedPayloadBytes + inflatedContentBytes - imageCompressedBytes + imageInflatedBytes;

  int get contentModelBytes => modelBytes + heapModelBytes + imageInflatedBytes;

  int get contentCopiedBytes => copiedBytes - compressedPayloadBytes + heapCopiedBytes - imageCompressedBytes;
}

/// The counts of [bytes]; throws [ViFormatException] when the file does not parse.
WriterAttribution attributeVi(Uint8List bytes) {
  final counts = accountNative(bytes);
  int of(AccountKey key) => counts[key.index];
  return WriterAttribution(
    fileLength: of(AccountKey.file),
    byteExact: ViDoc.read(bytes, (doc) => _same(doc.emit(), bytes), heaps: false),
    headerBytes: of(AccountKey.header),
    infoStructBytes: of(AccountKey.info),
    sectionPrefixBytes: of(AccountKey.sectionLengths),
    typedPayloadBytes: of(AccountKey.decoded),
    alignPadBytes: of(AccountKey.alignment),
    infoRawBytes: of(AccountKey.infoRetained),
    gapBytes: of(AccountKey.gaps),
    compressedPayloadBytes: of(AccountKey.compressed),
    untypedPayloadBytes: of(AccountKey.undecoded),
    inflatedContentBytes: of(AccountKey.inflated),
    heapModelBytes: of(AccountKey.inflatedDecoded),
    heapCopiedBytes: of(AccountKey.inflatedUndecoded),
    imageCompressedBytes: of(AccountKey.imageCompressed),
    imageInflatedBytes: of(AccountKey.imageInflated),
  );
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
