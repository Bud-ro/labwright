/// `VINS` - VI Instances
///
/// The instance VIs of the caller's Express VIs. The first section is their directory: a
/// `u32` count, then one 256-byte slot per instance holding its name as a Pascal string padded
/// with zeros. Each later section is one instance, in directory order: a complete VI file
/// parsed like the VI that embeds it, with its own diagram, panel and compiled code but never
/// an embedded VI of its own. [readEmbeddedVis] lists the instances as [ViEmbeddedVi].
/// TODO: the directory section has no layout class; the layout below is an instance's.
///
/// ```text
/// offset  size  field    type   meaning
/// 0       rest  file     u8[]   A whole VI file, parsed like the VI that embeds it.
/// ```
library;

import 'dart:typed_data';

import '../byte_layout.dart';
import '../doc/vi_doc.dart';
import '../viparse.dart';

/// The fields of a `VINS` payload.
abstract final class Vins {
  static const file = Bytes(0); // A whole VI file, parsed like the VI that embeds it.

  static const layout = ByteLayout([file]);
}

ViSummary decodeEmbeddedVi(Uint8List bytes) => parseVi(bytes);

abstract final class VinsDirectory {
  static const sectionIndex = 0;
  static const countSize = 4;
  static const slotSize = 256;

  static List<String> names(Uint8List bytes) {
    if (bytes.length < countSize) return const [];
    final count = ByteData.sublistView(bytes).getUint32(0);
    final out = <String>[];
    for (var at = countSize; out.length < count && at + slotSize <= bytes.length; at += slotSize) {
      out.add(String.fromCharCodes(bytes, at + 1, at + 1 + bytes[at]));
    }
    return out;
  }
}

/// One embedded VI: its name in the directory, else the one its own payload carries, its size,
/// and its bytes.
class ViEmbeddedVi {
  ViEmbeddedVi({required this.name, required this.sizeBytes, this.bytes});

  final String? name;

  final int sizeBytes;

  final Uint8List? bytes;
}

List<ViEmbeddedVi> readEmbeddedVis(Uint8List viBytes) => embeddedVisOf(sectionsOrEmpty(viBytes));

List<ViEmbeddedVi> embeddedVisOf(Iterable<ViSection> sections) {
  final out = <ViEmbeddedVi>[];
  var names = const <String>[];
  for (final section in sections) {
    if (section.tag != 'VINS') continue;
    if (section.index == VinsDirectory.sectionIndex) {
      names = VinsDirectory.names(section.stored);
      continue;
    }
    String? name = out.length < names.length ? names[out.length] : null;
    if (name == null) {
      try {
        name = decodeEmbeddedVi(section.stored).name;
      } on ViFormatException {
        name = null;
      }
    }
    out.add(ViEmbeddedVi(name: name, sizeBytes: section.stored.length, bytes: section.stored));
  }
  return out;
}
