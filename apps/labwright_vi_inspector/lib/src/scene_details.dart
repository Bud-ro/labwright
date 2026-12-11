import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwCatalogue, LwClassRole, LwHeapKind, LwStanding;

import 'diagram_scene.dart';

const int _hexRadix = 16;

final Map<int, int> _diagramClassRow = {
  for (var i = 0; i < LwCatalogue.classes.length; i++)
    if (LwCatalogue.classes.heap(i) == LwHeapKind.diagram.value)
      LwCatalogue.classes.code(i): i,
};

final Map<int, int> _primitiveRow = {
  for (var i = 0; i < LwCatalogue.primitives.length; i++)
    LwCatalogue.primitives.id(i): i,
};

String diagramClassName(int classCode) => switch (_diagramClassRow[classCode]) {
  final row? => LwCatalogue.classes.name(row),
  null => 'class 0x${classCode.toRadixString(_hexRadix)}',
};

LwStanding diagramClassStanding(int classCode) =>
    switch (_diagramClassRow[classCode]) {
      final row? => LwStanding.of(LwCatalogue.classes.standing(row)),
      null => LwStanding.unnamed,
    };

String? primitiveName(int primResId) => switch (_primitiveRow[primResId]) {
  final row? => LwCatalogue.primitives.name(row),
  null => null,
};

String? primitiveBasis(int primResId) => switch (_primitiveRow[primResId]) {
  final row? => LwCatalogue.primitives.basis(row),
  null => null,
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
