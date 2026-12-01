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
import '../viparse.dart';

/// The fields of a `VINS` payload.
abstract final class Vins {
  static const file = Bytes(0); // A whole VI file, parsed like the VI that embeds it.

  static const layout = ByteLayout([file]);
}

ViSummary decodeEmbeddedVi(Uint8List bytes) => parseVi(bytes);

const int vinsDirectoryIndex = 0;

/// One embedded VI: its name when the payload parses, its size, and its bytes.
class ViEmbeddedVi {
  ViEmbeddedVi({required this.name, required this.sizeBytes, this.bytes});

  final String? name;

  final int sizeBytes;

  final Uint8List? bytes;
}

List<ViEmbeddedVi> readEmbeddedVis(Uint8List viBytes) {
  final out = <ViEmbeddedVi>[];
  final List<ViSection> sections;
  try {
    sections = readViSections(viBytes);
  } catch (_) {
    return out;
  }
  for (final section in sections) {
    if (section.tag != 'VINS' || section.index == vinsDirectoryIndex) continue;
    String? name;
    try {
      name = decodeEmbeddedVi(section.bytes).name;
    } on ViFormatException {
      name = null;
    }
    out.add(ViEmbeddedVi(name: name, sizeBytes: section.bytes.length, bytes: section.bytes));
  }
  return out;
}
