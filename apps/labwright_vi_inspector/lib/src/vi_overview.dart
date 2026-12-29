import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'diagram_scene.dart';

class EmbeddedFile {
  const EmbeddedFile({required this.name, required this.doc});
  final String name;
  final LwDoc doc;
}

class ViOverview {
  const ViOverview({
    required this.kind,
    this.name = '',
    this.version,
    this.title,
    this.subViNames = const [],
    this.typeCount = 0,
    this.namedTypeCount = 0,
    this.typeHistogram = const {},
    this.libraryNames = const [],
    this.embedded = const [],
    this.undecodedCount = 0,
    this.hasFrontPanel = false,
    this.hasBlockDiagram = false,
    this.hasConnectorPane = false,
    this.hasLinks = false,
  });

  factory ViOverview.of(LwDoc doc, DiagramScene? scene) {
    final histogram = <String, int>{};
    var named = 0;
    for (final t in doc.types.list) {
      histogram.update(typeCodeName(t.code), (n) => n + 1, ifAbsent: () => 1);
      if (t.label.isNotEmpty) named++;
    }
    final version = doc.version;
    return ViOverview(
      kind: doc.kind,
      name: doc.name,
      version: version == null ? null : versionText(version),
      title: doc.windowTitle,
      subViNames: {
        for (final o in scene?.objects ?? const <SceneObject>[])
          if (o.subViName case final name?) name,
      }.toList(),
      typeCount: doc.types.list.length,
      namedTypeCount: named,
      typeHistogram: histogram,
      libraryNames: doc.libraries.toList(),
      embedded: [
        for (final f in [...doc.members, ...doc.instances])
          EmbeddedFile(name: f.name, doc: f.doc),
      ],
      undecodedCount: doc.undecoded.length,
      hasFrontPanel: doc.frontPanel != null,
      hasBlockDiagram: doc.blockDiagram != null,
      hasConnectorPane:
          doc.types.connectorPane?.function?.parameters.isNotEmpty ?? false,
      hasLinks: [
        doc.links.vi,
        doc.links.panel,
        doc.links.diagram,
        doc.links.dataSpace,
      ].any((l) => l != null && l.items.isNotEmpty),
    );
  }

  final LwDocKind kind;
  final String name;
  final String? version;
  final String? title;
  final List<String> subViNames;
  final int typeCount;
  final int namedTypeCount;
  final Map<String, int> typeHistogram;
  final List<String> libraryNames;
  final List<EmbeddedFile> embedded;
  final int undecodedCount;
  final bool hasFrontPanel;
  final bool hasBlockDiagram;
  final bool hasConnectorPane;
  final bool hasLinks;
}

String typeCodeName(LwTypeCode code) =>
    code.name ?? '0x${code.value.toRadixString(16)}';

String versionText(LwVersion v) =>
    v.patch == 0 ? '${v.major}.${v.minor}' : '${v.major}.${v.minor}.${v.patch}';
