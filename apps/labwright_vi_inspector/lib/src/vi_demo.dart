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

LwDocSource sourceOfName(String name) => name.toLowerCase().endsWith('.png')
    ? LwDocSource.snippet
    : LwDocSource.rsrc;

ViLoad openVi(Uint8List bytes, LwDocSource source) {
  try {
    return ViLoad.ok(LwDocument.parse(bytes, source: source));
  } on LwException catch (e) {
    return _failed(e, source);
  }
}

Future<ViLoad> openViInBackground(Uint8List bytes, LwDocSource source) async {
  try {
    return ViLoad.ok(await LwDocument.parseInBackground(bytes, source: source));
  } on LwException catch (e) {
    return _failed(e, source);
  }
}

ViLoad _failed(LwException e, LwDocSource source) =>
    ViLoad.failed(switch ((e.status, source)) {
      (LwStatus.notRsrc, LwDocSource.snippet) => kNoEmbeddedViMessage,
      (LwStatus.notRsrc, LwDocSource.rsrc) => 'Not a LabVIEW file',
      _ => 'Could not read this LabVIEW file: ${e.status.name}',
    });
