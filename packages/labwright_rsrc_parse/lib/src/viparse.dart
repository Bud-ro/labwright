import 'dart:typed_data';

import 'block_tag.dart';
import 'blocks/LIvi_LIbd_LIfp_LIds_link_info.dart';
import 'doc/vi_doc.dart';
import 'generated/catalogue.dart' show LinkKind;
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

  /// The VI name: the name at the start of the info area's name table.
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

bool _allPrintable(Uint8List bytes, int start, int end) {
  for (var i = start; i < end; i++) {
    if (bytes[i] < 0x20 || bytes[i] >= 0x7f) return false;
  }
  return true;
}

/// The sections of a VI, or none when the file does not parse.
List<ViSection> sectionsOrEmpty(Uint8List bytes) {
  try {
    return readViSections(bytes);
  } catch (_) {
    return const [];
  }
}

/// The file's sections, in block-list order.
List<ViSection> readViSections(Uint8List bytes) => ViDoc.parse(bytes, heaps: false).sections;

/// Reads the header and block list; throws [ViFormatException] when they are not an RSRC.
ViSummary parseVi(Uint8List bytes) => ViDoc.read(bytes, summaryOf, heaps: false);

ViSummary summaryOf(ViDoc doc) {
  final blocks = <String>[];
  final seen = <String>{};
  for (final block in doc.blocks) {
    if (!_allPrintable(Uint8List.fromList(block.tag.codeUnits), 0, 4)) break;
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

/// [subViNamesOf] over the sections of [bytes]; empty when the file does not parse.
List<String> readSubViNames(Uint8List bytes) => subViNamesOf(sectionsOrEmpty(bytes));

/// The names of the sub-VIs the block diagram calls: the last component of the qualified name
/// of each [_calledSubVis] entry, the first of each name in link order, compared without case.
/// A VI that calls itself is listed. Of an `LIbd` whose walk stopped ([ViLinkInfo.walk]), only
/// the entries before the stop are.
List<String> subViNamesOf(List<ViSection> sections) {
  final seen = <String>{};
  return [
    for (final entry in _calledSubVis(sections))
      if (seen.add(entry.qualifiedName.last.toLowerCase())) entry.qualifiedName.last,
  ];
}

const _instanceQualifier = 'Instance';

/// The `IUVI` entries of `LIbd` that name a VI: not the ones without a qualified name, and not
/// the ones qualified `Instance` and a number, which link the VI's own instance VIs.
Iterable<ViLinkEntryFramed> _calledSubVis(Iterable<ViSection> sections) => subViLinksOf(sections).where(
  (entry) => switch (entry.qualifiedName) {
    [] => false,
    [_instanceQualifier, final index] => int.tryParse(index) == null,
    _ => true,
  },
);

/// The block diagram's sub-VI link entries (`LIbd` kind `IUVI`), in link order: each callee's
/// library-qualified name and path record.
List<ViLinkEntryFramed> readSubViLinks(Uint8List bytes) {
  final List<ViSection> sections;
  try {
    sections = readViSections(bytes);
  } catch (_) {
    return const [];
  }
  return subViLinksOf(sections);
}

/// [readSubViLinks] over the [sections] of one document.
List<ViLinkEntryFramed> subViLinksOf(Iterable<ViSection> sections) {
  final libd = sections.where((section) => section.tag == BlockTag.libd.tag).firstOrNull;
  if (libd == null) return const [];
  final ViLinkInfo info;
  try {
    info = ViLinkInfo.ofSection(libd);
  } on ViFormatException {
    return const [];
  }
  return [
    for (final entry in info.entries)
      if (entry is ViLinkEntryFramed && entry.kind == LinkKind.iuvi.tag) entry,
  ];
}

List<ViLinkEntryFramed> classMemberLinksOf(Iterable<ViSection> sections) {
  final libd = sections.where((section) => section.tag == BlockTag.libd.tag).firstOrNull;
  if (libd == null) return const [];
  final ViLinkInfo info;
  try {
    info = ViLinkInfo.ofSection(libd);
  } on ViFormatException {
    return const [];
  }
  return [
    for (final entry in info.entries)
      if (entry is ViLinkEntryFramed && entry.memberName != null) entry,
  ];
}

/// The path of each sub-VI the block diagram calls, the first of each file name in link order,
/// compared without case; see [subViNamesOf].
List<ViPath> readSubViPaths(Uint8List bytes) {
  final seen = <String>{};
  return [
    for (final entry in _calledSubVis(sectionsOrEmpty(bytes)))
      if (entry.path case final path? when path.fileName.isNotEmpty && seen.add(path.fileName.toLowerCase())) path,
  ];
}
