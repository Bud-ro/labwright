import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

class ViLoad {
  const ViLoad.ok(LwDocument this.document) : error = null;
  const ViLoad.failed(String this.error) : document = null;

  final LwDocument? document;
  final String? error;

  bool get isOk => document != null;
}

const String kNoEmbeddedViMessage =
    'This PNG carries no embedded VI (no niVI chunk) — only VI-snippet PNGs can be opened.';

ViLoad openVi(Uint8List bytes, {String? fileName}) {
  final png = fileName?.toLowerCase().endsWith('.png') ?? false;
  try {
    return ViLoad.ok(
      png ? LwDocument.parsePng(bytes) : LwDocument.parse(bytes),
    );
  } on LwException catch (e) {
    if (e.status == LwStatus.noFileInside) {
      return const ViLoad.failed(kNoEmbeddedViMessage);
    }
    return ViLoad.failed(
      png
          ? 'Not a VI-snippet PNG: ${e.status.name}'
          : 'Not a LabVIEW RSRC (.vi/.ctl) file: ${e.status.name}',
    );
  }
}
