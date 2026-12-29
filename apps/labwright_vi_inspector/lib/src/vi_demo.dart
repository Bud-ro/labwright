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

ViLoad openVi(Uint8List bytes) {
  try {
    return ViLoad.ok(LwDocument.parse(bytes));
  } on LwException catch (e) {
    return _failed(e);
  }
}

Future<ViLoad> openViInBackground(Uint8List bytes) async {
  try {
    return ViLoad.ok(await LwDocument.parseInBackground(bytes));
  } on LwException catch (e) {
    return _failed(e);
  }
}

ViLoad _failed(LwException e) => ViLoad.failed(switch (e.status) {
  LwStatus.noFileInside => kNoEmbeddedViMessage,
  LwStatus.notRsrc => 'Neither a LabVIEW file nor a VI-snippet PNG',
  _ => 'Could not read this LabVIEW file: ${e.status.name}',
});
