import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'doc/vi_doc.dart';

bool _looksCompressed(Uint8List bytes) => bytes.length >= 6 && bytes[4] == 0x78;

const int _maxDecompressed = 64 * 1024 * 1024;

/// Whether the payload has the compressed envelope: a `u32` inflated length followed by a
/// zlib stream.
bool isCompressedHeapPayload(Uint8List payload) => _looksCompressed(payload);

/// The inflated payload, or null when the envelope is absent, the declared length exceeds
/// 64 MiB, or the stream does not inflate to the declared length.
Uint8List? inflateHeapPayload(Uint8List payload) {
  if (!_looksCompressed(payload)) return null;
  final declared = ByteData.sublistView(payload).getUint32(0);
  if (declared > _maxDecompressed) return null;
  try {
    final out = const ZLibDecoder().decodeBytes(Uint8List.sublistView(payload, 4), verify: true);
    return out.length == declared ? out : null;
  } catch (_) {
    return null;
  }
}

/// [section] with its stored payload inflated when it carries the compressed envelope.
ViSection inflateSection(ViSection section) {
  final out = section.compressed ? null : inflateHeapPayload(section.stored);
  return out == null
      ? section
      : ViSection.loose(
          section.tag,
          out,
          index: section.index,
          secRel: section.secRel,
          stored: section.stored,
          compressed: true,
        );
}

/// The file's own sections, each inflated when compressed.
List<ViSection> decodeSections(Uint8List viBytes) => ViDoc.parse(viBytes).sections;
