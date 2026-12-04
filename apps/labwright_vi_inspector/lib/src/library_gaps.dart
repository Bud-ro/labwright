import 'package:labwright_rsrc/labwright_rsrc.dart' show LwDiagramClasses;

import 'diagram_scene.dart';
import 'vi_images.dart';

const int libraryGapArrayIndex = 0;

const String _dataSpaceImageTag = 'DSIM';

List<(SceneObject, EmbeddedPng)> libraryGapXnodeFacades(
  DiagramScene scene,
  List<EmbeddedPng> pngs,
) {
  final xnodes = [
    for (final o in scene.objects)
      if (o.classCode == LwDiagramClasses.xnode && o.bounds != null) o,
  ];
  final images = [
    for (final p in pngs)
      if (p.tag == _dataSpaceImageTag) p,
  ];
  return [
    for (var k = 0; k < xnodes.length && k < images.length; k++)
      (xnodes[k], images[k]),
  ];
}
