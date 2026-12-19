import 'package:labwright_rsrc/labwright_rsrc.dart'
    show
        LwCatalog,
        LwClassRole,
        LwDiagramClass,
        LwNameBasis,
        LwStanding,
        lwNone;

import 'diagram_scene.dart';

const int _hexRadix = 16;

String diagramClassName(int classCode) =>
    switch (LwDiagramClass.of(classCode)) {
      final c? => LwCatalog.classes.name(c.row),
      null => 'class 0x${classCode.toRadixString(_hexRadix)}',
    };

LwStanding diagramClassStanding(int classCode) =>
    switch (LwDiagramClass.of(classCode)) {
      final c? => LwCatalog.classes.standing(c.row),
      null => LwStanding.unnamed,
    };

String? primitiveName(int primResId) =>
    switch (LwCatalog.primitives.find(primResId)) {
      lwNone => null,
      final r => LwCatalog.primitives.name(r),
    };

LwNameBasis? primitiveBasis(int primResId) =>
    switch (LwCatalog.primitives.find(primResId)) {
      lwNone => null,
      final r => LwCatalog.primitives.nameBasis(r),
    };

String primitiveSlug(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

typedef SceneOutline = ({
  Map<String, int> structuresByClass,
  List<String> labeledNodes,
  int nodeCount,
  Map<LwStanding, int> standing,
});

SceneOutline sceneOutline(Iterable<SceneObject> drawn) {
  final byClass = <String, int>{};
  final labeledNodes = <String>[];
  var nodeCount = 0;
  final standing = <LwStanding, int>{};
  for (final o in drawn) {
    if (o.role == LwClassRole.structure) {
      final name = diagramClassName(o.classCode);
      byClass[name] = (byClass[name] ?? 0) + 1;
    } else if (o.role == LwClassRole.node) {
      nodeCount++;
      final label = o.text.trim();
      if (label.isNotEmpty && !labeledNodes.contains(label)) {
        labeledNodes.add(label);
      }
    } else {
      continue;
    }
    final s = diagramClassStanding(o.classCode);
    standing[s] = (standing[s] ?? 0) + 1;
  }
  return (
    structuresByClass: byClass,
    labeledNodes: labeledNodes,
    nodeCount: nodeCount,
    standing: standing,
  );
}

Set<SceneObject> sceneMembersOf(DiagramScene scene, SceneObject? object) {
  if (object == null) return const {};
  final structure = object.role == LwClassRole.structure;
  return {
    for (var i = object.index + 1; i < object.end; i++)
      if (scene.objects[i] case final m
          when m.drawn &&
              (!structure ||
                  m.role == LwClassRole.node ||
                  m.role == LwClassRole.structure))
        m,
  };
}

final RegExp _helpMarkupTag = RegExp(r'<\s*/?\s*[A-Za-z][A-Za-z0-9]*\s*>');
final RegExp _interiorSpaces = RegExp(r'[ \t]{2,}');

String stripHelpMarkup(String helpText) {
  final out = helpText
      .replaceAll(_helpMarkupTag, '')
      .replaceAll(_interiorSpaces, ' ')
      .trim();
  return out.isEmpty ? helpText.trim() : out;
}
