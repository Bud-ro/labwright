/// The instance VIs of a VI's Express VIs, read from the `instance` rows a parse pairs with the
/// directory of the `VINS` block.
library;

import 'dart:typed_data';

import 'byte_layout.dart';
import 'doc/vi_doc.dart';
import 'generated/catalogue.dart';
import 'viparse.dart';

/// One embedded VI: its name in the directory, else the one its own payload carries, its size,
/// and its bytes.
class ViEmbeddedVi {
  ViEmbeddedVi({required this.name, required this.sizeBytes, this.bytes});

  final String? name;

  final int sizeBytes;

  final Uint8List? bytes;
}

List<ViEmbeddedVi> readEmbeddedVis(Uint8List viBytes) => embeddedVisOf(sectionsOrEmpty(viBytes));

/// The instances of every document that has a `VINS` section among [sections].
List<ViEmbeddedVi> embeddedVisOf(Iterable<ViSection> sections) {
  final docs = <ViDoc>{};
  return [
    for (final section in sections)
      if (section.tag == BlockTag.vins.tag && docs.add(section.doc)) ..._instancesOf(section.doc),
  ];
}

Iterable<ViEmbeddedVi> _instancesOf(ViDoc doc) sync* {
  final rows = doc.tables.instance;
  final sections = doc.sections;
  for (var row = 0; row < rows.length; row++) {
    final stored = sections[rows.section[row]].stored;
    final slotAt = rows.slotAt[row];
    String? name;
    if (slotAt != 0) {
      name = PStr.readAt(ByteData.sublistView(sections[rows.directory[row]].bytes), slotAt);
    } else {
      try {
        name = parseVi(stored).name;
      } on ViFormatException {
        name = null;
      }
    }
    yield ViEmbeddedVi(name: name, sizeBytes: stored.length, bytes: stored);
  }
}
