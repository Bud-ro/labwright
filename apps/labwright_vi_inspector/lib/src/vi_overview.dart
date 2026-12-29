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
    final vi = doc.vi;
    for (final t in vi?.types.list ?? const <LwType>[]) {
      histogram.update(typeCodeName(t.code), (n) => n + 1, ifAbsent: () => 1);
      if (t.label.isNotEmpty) named++;
    }
    final version = doc.vi?.version;
    return ViOverview(
      kind: doc.kind,
      name: vi?.name ?? '',
      version: version == null ? null : versionText(version),
      title: switch (vi?.frontPanel.windowTitle) {
        null || '' => null,
        final title => title,
      },
      subViNames: {
        for (final o in scene?.objects ?? const <SceneObject>[])
          if (o.subViName case final name?) name,
      }.toList(),
      typeCount: vi?.types.list.length ?? 0,
      namedTypeCount: named,
      typeHistogram: histogram,
      libraryNames: vi?.libraries.toList() ?? const [],
      embedded: [
        for (final m in doc.llb?.members ?? const <LwLlbMember>[])
          if (m.doc case final held?) EmbeddedFile(name: m.name, doc: held),
        for (final held in vi?.instances ?? const <LwDoc>[])
          EmbeddedFile(name: held.vi?.name ?? '', doc: held),
      ],
      undecodedCount: doc.undecoded.length,
      hasFrontPanel: vi?.frontPanel.root != null,
      hasBlockDiagram: vi?.blockDiagram.root != null,
      hasConnectorPane:
          vi?.types.connectorPane?.function?.parameters.isNotEmpty ?? false,
      hasLinks: [
        vi?.links,
        vi?.frontPanel.links,
        vi?.blockDiagram.links,
        vi?.dataSpaceLinks,
      ].any((l) => l != null && l.isNotEmpty),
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
