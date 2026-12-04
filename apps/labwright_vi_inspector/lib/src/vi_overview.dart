import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'library_gaps.dart';
import 'rsrc_facts.dart';

class TagComponent {
  const TagComponent({
    required this.tag,
    required this.sectionCount,
    required this.inflatedBytes,
    required this.compressed,
  });
  final String tag;
  final int sectionCount;
  final int inflatedBytes;
  final bool compressed;
}

class EmbeddedFile {
  const EmbeddedFile({required this.name, required this.sizeBytes, this.bytes});
  final String? name;
  final int sizeBytes;
  final Uint8List Function()? bytes;
}

class ViOverview {
  const ViOverview({
    required this.kind,
    required this.creator,
    required this.format,
    required this.tags,
    this.name,
    this.versionText,
    this.savingVersion,
    this.title,
    this.subViNames = const [],
    this.typeCount = 0,
    this.namedTypeCount = 0,
    this.typeHistogram = const {},
    this.libraryNames = const [],
    this.embedded = const [],
    this.components = const [],
    this.hasFrontPanel = false,
    this.hasBlockDiagram = false,
    this.hasConnectorPane = false,
    this.hasLinks = false,
  });

  factory ViOverview.of(RsrcDocument doc) {
    final byTag = <String, ({int count, int bytes, bool compressed})>{};
    final embedded = <EmbeddedFile>[];
    for (var s = 0; s < doc.sections.length; s++) {
      final tag = doc.sectionTag(s);
      final before = byTag[tag] ?? (count: 0, bytes: 0, compressed: false);
      byTag[tag] = (
        count: before.count + 1,
        bytes: before.bytes + doc.bodyLength(s),
        compressed: before.compressed || doc.sections.compressed(s) != 0,
      );
      if (doc.sections.bodyTable(s) == LwTable.files) {
        final inner = doc.open(s);
        final name = doc.sections.name(s).isEmpty
            ? viFileName(inner)
            : doc.text(doc.sections.name(s));
        embedded.add(
          EmbeddedFile(
            name: name,
            sizeBytes: inner.extents.len(0),
            bytes: inner.emit,
          ),
        );
      }
    }
    final components = [
      for (final MapEntry(key: tag, value: v) in byTag.entries)
        TagComponent(
          tag: tag,
          sectionCount: v.count,
          inflatedBytes: v.bytes,
          compressed: v.compressed,
        ),
    ]..sort((a, b) => b.inflatedBytes.compareTo(a.inflatedBytes));
    final histogram = <String, int>{};
    var typeCount = 0, named = 0;
    if (doc.typePools.length > 0) {
      final first = doc.typePools.typesFirst(0);
      typeCount = doc.typePools.typesCount(0);
      for (var t = first; t < first + typeCount; t++) {
        histogram.update(
          typeCodeName(doc.types.code(t)),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        if (doc.types.hasLabel(t) != 0) named++;
      }
    }
    final versions = doc.versions;
    var hasPanel = false, hasDiagram = false;
    for (var o = 0; o < doc.objects.length; o++) {
      if (doc.objects.heap(o) == LwHeapKind.panel.value) {
        hasPanel = true;
      } else {
        hasDiagram = true;
      }
    }
    return ViOverview(
      kind: doc.fileKind(),
      creator: doc.fileCreator(),
      format: doc.files.format(0),
      tags: doc.tagsInOrder(),
      name: viFileName(doc),
      versionText: versions.length == 0
          ? null
          : doc.text(versions.versionText(0)),
      savingVersion: savingVersionText(doc),
      title: windowTitle(doc),
      subViNames: subViNamesOf(doc),
      typeCount: typeCount,
      namedTypeCount: named,
      typeHistogram: histogram,
      libraryNames: owningLibraryNames(doc),
      embedded: embedded,
      components: components,
      hasFrontPanel: hasPanel,
      hasBlockDiagram: hasDiagram,
      hasConnectorPane: doc.paneSlots.length > 0,
      hasLinks: doc.links.length > 0,
    );
  }

  final String kind;
  final String creator;
  final int format;
  final List<String> tags;
  final String? name;
  final String? versionText;
  final String? savingVersion;
  final String? title;
  final List<String> subViNames;
  final int typeCount;
  final int namedTypeCount;
  final Map<String, int> typeHistogram;
  final List<String> libraryNames;
  final List<EmbeddedFile> embedded;
  final List<TagComponent> components;
  final bool hasFrontPanel;
  final bool hasBlockDiagram;
  final bool hasConnectorPane;
  final bool hasLinks;
}

List<String> subViNamesOf(RsrcDocument doc) {
  final names = <String>{};
  final nodes = doc.nodes;
  for (var n = 0; n < nodes.length; n++) {
    if (nodes.kind(n) != LwNodeKind.subVi.value || nodes.what(n) == lwNone)
      continue;
    if (doc.linkName(nodes.what(n)).lastOrNull case final name?)
      names.add(name);
  }
  return names.toList();
}
