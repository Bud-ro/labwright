import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'doc/vi_doc.dart';

bool _looksCompressed(Uint8List bytes) => bytes.length >= 6 && bytes[4] == 0x78;

const int maxInflatedBytes = 64 * 1024 * 1024;

/// Whether the payload has the compressed envelope: a `u32` inflated length followed by a
/// zlib stream.
bool isCompressedHeapPayload(Uint8List payload) => _looksCompressed(payload);

/// The inflated payload, or null when the envelope is absent, the declared length exceeds
/// 64 MiB, or the stream does not inflate to the declared length.
Uint8List? inflateHeapPayload(Uint8List payload) {
  if (!_looksCompressed(payload)) return null;
  final declared = ByteData.sublistView(payload).getUint32(0);
  if (declared > maxInflatedBytes) return null;
  try {
    final out = const ZLibDecoder().decodeBytes(Uint8List.sublistView(payload, 4), verify: true);
    return out.length == declared ? out : null;
  } catch (_) {
    return null;
  }
}

/// The file's own sections, each inflated when compressed.
List<ViSection> decodeSections(Uint8List viBytes) => ViDoc.parse(viBytes).sections;
