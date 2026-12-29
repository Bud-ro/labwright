import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwObjectClass, lwCatalog;

import 'diagram_scene.dart';

const int _hexRadix = 16;

final RegExp _wordStart = RegExp(r'(?<=[a-z0-9])(?=[A-Z])');

String diagramClassName(int classCode) {
  final name = LwObjectClass(classCode).name;
  if (name == null) return 'class 0x${classCode.toRadixString(_hexRadix)}';
  final words = name.split(_wordStart).join(' ').toLowerCase();
  return words[0].toUpperCase() + words.substring(1);
}

final Map<int, String> _primitiveNames = {
  for (final p in lwCatalog.primitives) p.id: p.name,
};

String? primitiveName(int primResId) => _primitiveNames[primResId];

String primitiveSlug(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

typedef SceneOutline = ({
  Map<String, int> structuresByClass,
  List<String> labeledNodes,
  int nodeCount,
});

SceneOutline sceneOutline(Iterable<SceneObject> drawn) {
  final byClass = <String, int>{};
  final labeledNodes = <String>[];
  var nodeCount = 0;
  for (final o in drawn) {
    if (o.role == SceneRole.structure) {
      final name = diagramClassName(o.classCode);
      byClass[name] = (byClass[name] ?? 0) + 1;
    } else if (o.role == SceneRole.node) {
      nodeCount++;
      final label = o.text.trim();
      if (label.isNotEmpty && !labeledNodes.contains(label)) {
        labeledNodes.add(label);
      }
    }
  }
  return (
    structuresByClass: byClass,
    labeledNodes: labeledNodes,
    nodeCount: nodeCount,
  );
}

Set<SceneObject> sceneMembersOf(DiagramScene scene, SceneObject? object) {
  if (object == null) return const {};
  final structure = object.role == SceneRole.structure;
  return {
    for (var i = object.index + 1; i < object.end; i++)
      if (scene.objects[i] case final m
          when m.drawn &&
              (!structure ||
                  m.role == SceneRole.node ||
                  m.role == SceneRole.structure))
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
