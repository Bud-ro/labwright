/// `VINS` - VI Instances
///
/// The instance VIs of the caller's Express VIs. The first section is their directory, a
/// [ViEmbeddedViDirectory]: a `u32` count, then one 256-byte slot per instance holding its name
/// as a Pascal string padded with zeros. Each later section is one instance, in directory order:
/// a complete VI file parsed like the VI that embeds it, with its own diagram, panel and compiled
/// code, and possibly a `VINS` block of its own, whose instances may embed further instances.
/// [readEmbeddedVis] lists the instances as [ViEmbeddedVi].
///
/// ```text
/// VINS:
/// offset  size  field    type   meaning
/// 0       rest  file     u8[]   A whole VI file, parsed like the VI that embeds it.
/// ViEmbeddedViDirectory:
/// offset  size      field    type                     meaning
/// 0       4         count    u32                      Number of instances.
/// 4       256·count slots    VinsDirectorySlot[count] One per instance, in section order.
///   +0    256       name     u8[256]                  The instance's name: a Pascal string, then zeros.
/// ```
library;

import 'dart:typed_data';

import '../byte_layout.dart';
import '../byte_record.dart';
import '../viparse.dart';

/// The fields of a `VINS` payload.
abstract final class Vins {
  static const file = Bytes(0); // A whole VI file, parsed like the VI that embeds it.

  static const layout = ByteLayout([file]);
}

ViSummary decodeEmbeddedVi(Uint8List bytes) => parseVi(bytes);

const int vinsDirectoryIndex = 0;

abstract final class VinsDirectorySlot {
  static const name = Bytes(0, size: 256); // The instance's name: a Pascal string, then zeros.

  static const layout = ByteLayout([name]);
}

final class ViEmbeddedViDirectory extends ByteRecord {
  ViEmbeddedViDirectory(Uint8List bytes) : super(bytes, layout) {
    assert(view.lengthInBytes == _slots.offset + count * _slotSize, 'the slots tile the directory');
  }

  /// Number of instances.
  int get count => _count.read(view);

  String nameAt(int index) => PStr.readAt(view, _slots.offset + index * _slotSize);

  List<String> get names => [for (var i = 0; i < count; i++) nameAt(i)];

  static final int _slotSize = VinsDirectorySlot.layout.size!;

  static const _count = U32(0);
  static const _slots = Entries(4, VinsDirectorySlot.layout, count: _count); // One per instance, in section order.

  static const layout = ByteLayout([_count, _slots]);
}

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
