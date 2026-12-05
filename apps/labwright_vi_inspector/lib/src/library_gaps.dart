import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwDiagramClasses, RsrcDocument;

import 'diagram_scene.dart';
import 'vi_images.dart';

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

const int _evaluationWatermarkBit = 27;
const int _studentWatermarkBit = 28;
const int _watermarkBits =
    1 << _evaluationWatermarkBit | 1 << _studentWatermarkBit;

bool libraryGapRendersWatermark(RsrcDocument document) {
  final records = document.saveRecords;
  for (var r = 0; r < records.length; r++) {
    if (records.statusFlags(r) & _watermarkBits != 0) return true;
  }
  return false;
}
