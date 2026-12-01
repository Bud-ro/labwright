import 'dart:typed_data';

import 'block_tag.dart';
import 'blocks/LIvi_LIbd_LIfp_LIds_link_info.dart';
import 'blocks/vers_version.dart';
import 'container.dart' show allPrintable, trailingPascalStart;
import 'doc/vi_doc.dart';
import 'generated/block_views.dart';
import 'pth0.dart';

/// Thrown when bytes do not hold an RSRC container this package can read.
class ViFormatException implements Exception {
  ViFormatException(this.message);
  final String message;
  @override
  String toString() => 'ViFormatException: $message';
}

/// The file-type 4CC at offset 8 of the header.
enum ViFileType {
  vi('LVIN'),

  control('LVCC');

  const ViFileType(this.fourCc);

  final String fourCc;

  static ViFileType? of(String fourCc) {
    for (final t in values) {
      if (t.fourCc == fourCc) return t;
    }
    return null;
  }
}

/// What a file is and which blocks it carries, read from the header and block list alone.
class ViSummary {
  ViSummary({
    required this.fileType,
    required this.creator,
    required this.formatVersion,
    required this.blocks,
    this.name,
  });

  final String fileType;

  final String creator;

  final int formatVersion;

  /// The block tags in block-list order.
  final List<String> blocks;

  /// The VI name from the info area's trailing Pascal string.
  final String? name;

  /// Null for a file type other than a VI or a control.
  ViFileType? get kind => ViFileType.of(fileType);

  bool get isVi => kind == ViFileType.vi;
  bool get isControl => kind == ViFileType.control;

  bool get hasBlockDiagram => blocks.any((tag) => BlockTag.of(tag)?.isBlockDiagramHeap ?? false);

  bool get hasFrontPanel => blocks.any((tag) => BlockTag.of(tag)?.isFrontPanelHeap ?? false);

  bool get hasConnectorPane => blocks.contains('CONP');

  bool get hasSubViLinks => blocks.contains('LIvi') || blocks.contains('LIbd') || blocks.contains('LIfp');

  Map<String, Object?> toJson() => {
    'fileType': fileType,
    'creator': creator,
    'formatVersion': formatVersion,
    'name': name,
    'blocks': blocks,
    'hasBlockDiagram': hasBlockDiagram,
    'hasFrontPanel': hasFrontPanel,
    'hasConnectorPane': hasConnectorPane,
    'hasSubViLinks': hasSubViLinks,
  };

  String describe() {
    final kind = switch (this.kind) {
      ViFileType.vi => 'VI',
      ViFileType.control => 'control/typedef',
      null => fileType,
    };
    final caps = [
      if (hasFrontPanel) 'front panel',
      if (hasBlockDiagram) 'block diagram (logic)',
      if (hasConnectorPane) 'connector pane',
      if (hasSubViLinks) 'sub-VI links',
    ];
    return '${name ?? '(unnamed)'} — $kind, ${blocks.length} resource blocks'
        '${caps.isEmpty ? '' : '; has ${caps.join(', ')}'}';
  }
}

final _pathSep = RegExp(r'[\\/]');

String _baseName(String path) => path.split(_pathSep).last;

/// The embedded-namespace sections of a VI, or none when the file does not parse.
List<ViSection> embeddedSectionsOrEmpty(Uint8List bytes) {
  try {
    return readEmbeddedSections(bytes);
  } catch (_) {
    return const [];
  }
}

/// The file's own sections, in block-list order.
List<ViSection> readViSections(Uint8List bytes) => ViDoc.parse(bytes, heaps: false).sections;

/// The sections of embedded resources (`LIBN`, `VINS`).
List<ViSection> readEmbeddedSections(Uint8List bytes) => ViDoc.parse(bytes, heaps: false).embeddedSections;

/// Reads the header and block list; throws [ViFormatException] when they are not an RSRC.
ViSummary parseVi(Uint8List bytes) => ViDoc.read(bytes, summaryOf, heaps: false);

ViSummary summaryOf(ViDoc doc) {
  final blocks = <String>[];
  final seen = <String>{};
  for (final block in doc.blocks) {
    if (!allPrintable(Uint8List.fromList(block.tag.codeUnits), 0, 4)) break;
    if (seen.add(block.tag)) blocks.add(block.tag);
  }
  return ViSummary(
    fileType: doc.fileType,
    creator: doc.creator,
    formatVersion: doc.formatVersion,
    blocks: blocks,
    name: doc.name,
  );
}

List<String> readSubViNames(Uint8List bytes) {
  final ViDoc doc;
  try {
    doc = ViDoc.parse(bytes, heaps: false);
  } catch (_) {
    return const [];
  }
  try {
    return subViNamesOf(doc.sections, bytes);
  } finally {
    doc.dispose();
  }
}

/// [readSubViNames] over the [sections] already read from [bytes].
List<String> subViNamesOf(List<ViSection> sections, Uint8List bytes) {
  Uint8List? sectionBytes(String tag) {
    for (final section in sections) {
      if (section.tag == tag) return section.stored;
    }
    return null;
  }

  final libd = sectionBytes('LIbd');
  if (libd == null || libd.isEmpty) return const [];

  final self = <String>{};
  final livi = sectionBytes('LIvi');
  if (livi != null) {
    final names = _pascalViNames(livi);
    if (names.isNotEmpty) self.add(_baseName(names.first).toLowerCase());
  }
  final trailing = _trailingName(bytes);
  if (trailing != null && trailing.toLowerCase().endsWith('.vi')) {
    self.add(_baseName(trailing).toLowerCase());
  }

  final seen = <String>{};
  final out = <String>[];
  for (final name in _pascalViNames(libd)) {
    final base = _baseName(name);
    final key = base.toLowerCase();
    if (self.contains(key)) continue;
    if (seen.add(key)) out.add(base);
  }
  return out;
}

/// The block diagram's sub-VI link entries (`LIbd` kind `IUVI`), in link order: each callee's
/// library-qualified name and path record.
List<ViLinkEntryFramed> readSubViLinks(Uint8List bytes) {
  final List<ViSection> sections;
  try {
    sections = readViSections(bytes);
  } catch (_) {
    return const [];
  }
  ViSection? libd, vers;
  for (final section in sections) {
    if (section.tag == 'LIbd') libd ??= section;
    if (section.tag == 'vers') vers ??= section;
  }
  if (libd == null) return const [];
  final version = vers == null ? null : ViVersBlock.ofSection(vers).versionWord;
  return [
    for (final entry in ViLinkInfo(libd.bytes, version: version).entries)
      if (entry is ViLinkEntryFramed && entry.kind == 'IUVI') entry,
  ];
}

List<ViPath> readSubViPaths(Uint8List bytes) {
  List<ViSection> secs;
  try {
    secs = readViSections(bytes);
  } catch (_) {
    return const [];
  }
  Uint8List? libd;
  for (final section in secs) {
    if (section.tag == 'LIbd') {
      libd = section.stored;
      break;
    }
  }
  if (libd == null || libd.isEmpty) return const [];

  final out = <ViPath>[];
  final seen = <String>{};
  for (var i = 0; i + 12 <= libd.length; i++) {
    final extent = ViPath.extentAt(libd, i);
    if (extent == null) continue;
    final path = ViPath(Uint8List.sublistView(libd, i, i + extent));
    if (path.fileName.isEmpty) continue;
    if (seen.add(path.fileName.toLowerCase())) out.add(path);
  }
  return out;
}

List<String> _pascalViNames(Uint8List bytes) {
  final out = <String>[];
  for (var i = 0; i + 1 < bytes.length; i++) {
    final len = bytes[i];
    final end = i + 1 + len;
    if (len < 4 || end > bytes.length) continue;
    if (bytes[end - 3] != 0x2e || bytes[end - 2] | 0x20 != 0x76 || bytes[end - 1] | 0x20 != 0x69) continue;
    if (!allPrintable(bytes, i + 1, end)) continue;
    out.add(String.fromCharCodes(bytes, i + 1, end));
    i += len;
  }
  return out;
}

String? _trailingName(Uint8List bytes) {
  final at = trailingPascalStart(bytes);
  return at == null ? null : String.fromCharCodes(bytes, at + 1);
}
