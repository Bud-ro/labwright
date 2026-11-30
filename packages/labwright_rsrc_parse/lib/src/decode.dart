import 'dart:typed_data';

import 'doc/vi_doc.dart';

/// The file's own sections, each inflated when compressed.
List<ViSection> decodeSections(Uint8List viBytes) => ViDoc.parse(viBytes).sections;
