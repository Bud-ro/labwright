/// The passes both heaps share over the rows of a heap and its finished [HeapObjectTree]:
/// [rebaseLabelBounds], [bubbleItemsToControls], [bubbleHelpText] and
/// [reanchorScrolledControls] read the columns of a tree built by [HeapObjectTree.ofHeap] and
/// touch an object's view only where a pass changes it; [shiftSubtree] works on any tree.
library;

import '../generated/doc_tables.dart';
import 'heap_object.dart';

/// Re-bases every label's absolute bounds on its owner's, since a label's bounds record is
/// relative to the owner rather than the enclosing origin.
void rebaseLabelBounds<T extends HeapObject>(HeapObjectTree<T> tree) {
  final o = tree.rows!.object, first = tree.firstRow, end = first + tree.objects.length;
  final b = tree.rows!.objectBounds..detach();
  final label = tree.textLabelCode;
  for (var row = first; row < end; row++) {
    if (o.classCode[row] != label) continue;
    final at = o.bounds[row], owner = o.parent[row];
    if (at < 0 || owner < first) continue;
    final ownerAt = o.bounds[owner];
    if (ownerAt < 0) continue;
    final top = b.absBoundsTop[ownerAt], left = b.absBoundsLeft[ownerAt];
    b.absBoundsTop[at] = b.boundsTop[at] + top;
    b.absBoundsLeft[at] = b.boundsLeft[at] + left;
    b.absBoundsBottom[at] = b.boundsBottom[at] + top;
    b.absBoundsRight[at] = b.boundsRight[at] + left;
  }
}

/// Copies enum and ring items up to the nearest control terminal, at most twelve levels up.
void bubbleItemsToControls<T extends HeapObject>(HeapObjectTree<T> tree) {
  final o = tree.rows!.object, first = tree.firstRow, end = first + tree.objects.length;
  final details = tree.rows!.objectDetail;
  for (var row = first; row < end; row++) {
    final detail = o.detail[row];
    if (detail < 0 || details.itemsCount[detail] == 0) continue;
    var depth = 0;
    for (var owner = o.parent[row]; owner >= first && depth < 12; owner = o.parent[owner], depth++) {
      if (tree.isControlTerminalCode(o.classCode[owner])) {
        final control = tree.objects[owner - first];
        if (control.items.isEmpty) control.items = tree.objects[row - first].items;
        break;
      }
    }
  }
}

/// Copies an unbounded object's help text up to its nearest bounded ancestor.
void bubbleHelpText<T extends HeapObject>(HeapObjectTree<T> tree) {
  final o = tree.rows!.object, first = tree.firstRow, end = first + tree.objects.length;
  final details = tree.rows!.objectDetail;
  for (var row = first; row < end; row++) {
    final detail = o.detail[row];
    if (detail < 0 || o.bounds[row] >= 0 || details.present[detail] & ObjectDetailField.helpText.bit == 0) continue;
    final helpText = tree.objects[row - first].helpText;
    if (helpText == null || helpText.isEmpty) continue;
    for (var owner = o.parent[row]; owner >= first; owner = o.parent[owner]) {
      if (o.bounds[owner] >= 0) {
        tree.objects[owner - first].helpText ??= helpText;
        break;
      }
    }
  }
}

/// Shifts the absolute bounds of [root] and everything inside it by ([dLeft], [dTop]).
void shiftSubtree<T extends HeapObject>(HeapObjectTree<T> tree, T root, {required int dTop, required int dLeft}) {
  if (dTop == 0 && dLeft == 0) return;
  final work = <T>[root];
  while (work.isNotEmpty) {
    final object = work.removeLast();
    if (object.hasAbsBounds) object.shiftAbsBounds(dTop, dLeft);
    work.addAll(tree.childrenOf(object));
  }
}

/// Moves the control terminals under a scrolled pane so the group's top-left sits at the pane's
/// origin.
void reanchorScrolledControls<T extends HeapObject>(HeapObjectTree<T> tree) {
  final o = tree.rows!.object, first = tree.firstRow, end = first + tree.objects.length;

  int paneOf(int row) {
    for (var owner = o.parent[row]; owner >= first; owner = o.parent[owner]) {
      final classCode = o.classCode[owner];
      if (classCode == tree.paneCode) return owner;
      if (tree.isControlTerminalCode(classCode) || o.bounds[owner] >= 0) return -1;
    }
    return -1;
  }

  final groups = <int, List<int>>{};
  for (var row = first; row < end; row++) {
    if (o.bounds[row] < 0 || !tree.isControlTerminalCode(o.classCode[row])) continue;
    final pane = paneOf(row);
    if (pane >= 0) (groups[pane] ??= <int>[]).add(row);
  }

  for (final MapEntry(key: pane, value: controls) in groups.entries) {
    final paneAt = o.bounds[pane];
    if (paneAt < 0) continue;
    final b = tree.rows!.objectBounds..detach();
    var minTop = b.boundsTop[o.bounds[controls.first]], minLeft = b.boundsLeft[o.bounds[controls.first]];
    for (final control in controls) {
      final at = o.bounds[control];
      if (b.boundsTop[at] < minTop) minTop = b.boundsTop[at];
      if (b.boundsLeft[at] < minLeft) minLeft = b.boundsLeft[at];
    }
    for (final control in controls) {
      final at = o.bounds[control];
      final dTop = b.absBoundsTop[paneAt] + b.boundsTop[at] - minTop - b.absBoundsTop[at];
      final dLeft = b.absBoundsLeft[paneAt] + b.boundsLeft[at] - minLeft - b.absBoundsLeft[at];
      if (dTop != 0 || dLeft != 0) shiftSubtree(tree, tree.objects[control - first], dTop: dTop, dLeft: dLeft);
    }
  }
}
