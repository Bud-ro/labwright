/// The object tree of one front-panel heap: [FpPanel] indexes the objects by oid and parent,
/// and [buildFrontPanel] and [frontPanelOfHeap] build it from the rows the heap walk filled.
library;

import 'dart:typed_data';

import '../block_diagram/bd_build.dart' show looseHeapTables;
import '../block_tag.dart';
import '../cells/object_summary.dart' show boundsCorrected;
import '../generated/doc_tables.dart';
import '../heap/heap_object.dart';
import '../heap/heap_walk.dart';
import 'fp_object.dart';

/// The objects of one `FPHb` section, indexed by oid and parent.
class FpPanel extends HeapObjectTree<FpObject> {
  FpPanel({required super.objects, super.version, super.sectionIndex});

  FpPanel.ofHeap(DocTables tables, int heapRow, {super.version}) : super.ofHeap(tables, heapRow, FpObject.row);

  @override
  int get textLabelCode => FpObjectClass.textLabel.code;

  @override
  int get paneCode => FpObjectClass.pane.code;

  @override
  bool isControlTerminalCode(int classCode) => FpObjectClass.fromCode(classCode).isControlTerminal;

  /// The panel's top-level controls and indicators: the data objects with a type index.
  List<FpObject> get controls => [
    for (final object in whereRow((t, row) => t.object.present[row] & ObjectField.typeDescIdx.bit != 0))
      if (object.dataObject != null) object,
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
  final panel = FpPanel.ofHeap(tables, heapRow, version: version);
  final corrected = boundsCorrected(tables);
  if (!corrected) rebaseLabelBounds(panel);
  bubbleItemsToControls(panel);
  bubbleHelpText(panel);
  if (!corrected) reanchorScrolledControls(panel);
  return panel;
}
