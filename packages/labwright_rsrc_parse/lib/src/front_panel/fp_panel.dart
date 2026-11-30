/// The object tree of one front-panel heap: [FpPanel] indexes the objects by oid and parent,
/// and [buildFrontPanel] and [frontPanelOfHeap] build it from the rows the heap walk filled.
library;

import 'dart:typed_data';

import '../block_diagram/bd_build.dart' show looseHeapTables;
import '../block_tag.dart';
import '../generated/doc_tables.dart';
import '../heap/heap_object.dart';
import '../heap/heap_walk.dart';
import 'fp_object.dart';

/// The objects of one `FPHb` section, indexed by oid and parent.
class FpPanel extends HeapObjectTree<FpObject> {
  FpPanel({required super.objects, super.version, super.sectionIndex});

  /// The panel's top-level controls and indicators: the data objects with a type index.
  List<FpObject> get controls => [
    for (final object in objects)
      if (object.dataObject != null && object.typeDescIdx != null) object,
  ];
}

/// Builds the object tree of an `FPHb` body (the section payload including its length word),
/// see [frontPanelOfHeap].
FpPanel buildFrontPanel(Uint8List body, {String? version, int sectionIndex = 0}) {
  final tables = looseHeapTables(BlockTag.fphb.tag, body, sectionIndex: sectionIndex);
  return tables.heap.length == 0
      ? FpPanel(objects: [], version: version, sectionIndex: sectionIndex)
      : frontPanelOfHeap(tables, 0, version: version);
}

/// The object tree of the front-panel heap at [heapRow]. After the walk, label bounds are
/// re-based on their owner, items and help text bubble up to the owning control, and controls
/// under a scrolled pane are re-anchored.
FpPanel frontPanelOfHeap(DocTables tables, int heapRow, {String? version}) {
  final panel = FpPanel(
    objects: heapObjects(tables, heapRow, FpObject.row),
    version: version,
    sectionIndex: tables.section.index[tables.heap.section[heapRow]],
  );
  rebaseLabelBounds(panel);
  bubbleItemsToControls(panel);
  bubbleHelpText(panel);
  reanchorScrolledControls(panel);
  return panel;
}
