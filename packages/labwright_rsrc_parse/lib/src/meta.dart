import 'dart:typed_data';

import '../labwright_rsrc_parse.dart';

/// The version string and title read from `vers`.
class ViVersionInfo {
  const ViVersionInfo({this.version, this.title});

  final String? version;

  final String? title;
}

final RegExp _versionPattern = RegExp(r'^\d{1,2}\.\d');

/// Reads the first `vers` string that looks like a version and the title that follows a
/// `VIDS` marker.
ViVersionInfo decodeVersion(Uint8List viBytes) =>
    ViDoc.read(viBytes, (doc) => versionFromSections(doc.sections), heaps: false);

ViVersionInfo versionFromSections(Iterable<ViSection> sections) {
  String? version, title;
  for (final section in sections) {
    if (section.tag != 'vers') continue;
    final bytes = section.stored;
    for (final str in _pascalStrings(bytes)) {
      if (version == null && _versionPattern.hasMatch(str)) version = str;
    }
    title ??= _vidsTitle(bytes);
  }
  return ViVersionInfo(version: version, title: title);
}

/// Per-tag totals over a file's sections: how many, their raw and inflated byte sizes, and
/// whether any was compressed.
class BlockComponent {
  const BlockComponent({
    required this.tag,
    required this.sectionCount,
    required this.rawBytes,
    required this.decompressedBytes,
    required this.compressed,
  });

  final String tag;

  final int sectionCount;

  final int rawBytes;

  final int decompressedBytes;

  final bool compressed;
}

/// The per-tag totals of a VI, largest inflated size first.
List<BlockComponent> blockComponents(Uint8List viBytes) =>
    ViDoc.read(viBytes, (doc) => componentsFromDecoded(doc.sections), heaps: false);

List<BlockComponent> componentsFromDecoded(Iterable<ViSection> decoded) {
  final slotOfTag = <int, int>{};
  final tags = <String>[], counts = <int>[], rawBytes = <int>[], decompressedBytes = <int>[], compressed = <bool>[];
  for (final section in decoded) {
    var slot = slotOfTag[section.tagWord];
    if (slot == null) {
      slot = slotOfTag[section.tagWord] = tags.length;
      tags.add(section.tag);
      counts.add(0);
      rawBytes.add(0);
      decompressedBytes.add(0);
      compressed.add(false);
    }
    counts[slot]++;
    rawBytes[slot] += section.storedLength;
    decompressedBytes[slot] += section.length;
    if (section.compressed) compressed[slot] = true;
  }
  final out = [
    for (var slot = 0; slot < tags.length; slot++)
      BlockComponent(
        tag: tags[slot],
        sectionCount: counts[slot],
        rawBytes: rawBytes[slot],
        decompressedBytes: decompressedBytes[slot],
        compressed: compressed[slot],
      ),
  ];
  out.sort((a, b) => b.decompressedBytes.compareTo(a.decompressedBytes));
  return out;
}

String _pascalChars(Uint8List bytes, int start, int len) => String.fromCharCodes(bytes.sublist(start, start + len));

bool _allPrintable(Uint8List bytes, int start, int len) {
  for (var j = start; j < start + len; j++) {
    if (bytes[j] < 32 || bytes[j] >= 127) return false;
  }
  return true;
}

List<String> _pascalStrings(Uint8List bytes) {
  final out = <String>[];
  var i = 0;
  while (i < bytes.length) {
    final len = bytes[i];
    if (len >= 1 && len <= 120 && i + 1 + len <= bytes.length && _allPrintable(bytes, i + 1, len)) {
      out.add(_pascalChars(bytes, i + 1, len));
      i += 1 + len;
      continue;
    }
    i++;
  }
  return out;
}

String? _vidsTitle(Uint8List bytes) {
  for (var i = 0; i + 5 <= bytes.length; i++) {
    if (bytes[i] == 0x56 && bytes[i + 1] == 0x49 && bytes[i + 2] == 0x44 && bytes[i + 3] == 0x53) {
      final len = bytes[i + 4];
      if (len > 0 && i + 5 + len <= bytes.length && _allPrintable(bytes, i + 5, len)) {
        return _pascalChars(bytes, i + 5, len);
      }
    }
  }
  return null;
}
