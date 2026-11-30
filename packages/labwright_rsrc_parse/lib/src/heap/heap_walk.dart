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
  final label = tree.textLabelCode;
  for (var row = first; row < end; row++) {
    if (o.classCode[row] != label || o.present[row] & ObjectField.bounds.bit == 0) continue;
    final owner = o.parent[row];
    if (owner < first || o.present[owner] & ObjectField.absBounds.bit == 0) continue;
    final top = o.absBoundsTop[owner], left = o.absBoundsLeft[owner];
    o.absBoundsTop[row] = o.boundsTop[row] + top;
    o.absBoundsLeft[row] = o.boundsLeft[row] + left;
    o.absBoundsBottom[row] = o.boundsBottom[row] + top;
    o.absBoundsRight[row] = o.boundsRight[row] + left;
    o.present[row] |= ObjectField.absBounds.bit;
  }
}

/// Copies enum and ring items up to the nearest control terminal, at most twelve levels up.
void bubbleItemsToControls<T extends HeapObject>(HeapObjectTree<T> tree) {
  final o = tree.rows!.object, first = tree.firstRow, end = first + tree.objects.length;
  for (var row = first; row < end; row++) {
    if (o.itemsCount[row] == 0) continue;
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
  for (var row = first; row < end; row++) {
    if (o.present[row] & (ObjectField.helpText.bit | ObjectField.absBounds.bit) != ObjectField.helpText.bit) continue;
    final helpText = tree.objects[row - first].helpText;
    if (helpText == null || helpText.isEmpty) continue;
    for (var owner = o.parent[row]; owner >= first; owner = o.parent[owner]) {
      if (o.present[owner] & ObjectField.absBounds.bit != 0) {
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
  final placed = ObjectField.bounds.bit | ObjectField.absBounds.bit;

  int paneOf(int row) {
    for (var owner = o.parent[row]; owner >= first; owner = o.parent[owner]) {
      final classCode = o.classCode[owner];
      if (classCode == tree.paneCode) return owner;
      if (tree.isControlTerminalCode(classCode) || o.present[owner] & ObjectField.bounds.bit != 0) return -1;
    }
    return -1;
  }

  final groups = <int, List<int>>{};
  for (var row = first; row < end; row++) {
    if (o.present[row] & placed != placed || !tree.isControlTerminalCode(o.classCode[row])) continue;
    final pane = paneOf(row);
    if (pane >= 0) (groups[pane] ??= <int>[]).add(row);
  }

  for (final MapEntry(key: pane, value: controls) in groups.entries) {
    if (o.present[pane] & ObjectField.absBounds.bit == 0) continue;
    var minTop = o.boundsTop[controls.first], minLeft = o.boundsLeft[controls.first];
    for (final control in controls) {
      if (o.boundsTop[control] < minTop) minTop = o.boundsTop[control];
      if (o.boundsLeft[control] < minLeft) minLeft = o.boundsLeft[control];
    }
    for (final control in controls) {
      final dTop = o.absBoundsTop[pane] + o.boundsTop[control] - minTop - o.absBoundsTop[control];
      final dLeft = o.absBoundsLeft[pane] + o.boundsLeft[control] - minLeft - o.absBoundsLeft[control];
      if (dTop != 0 || dLeft != 0) shiftSubtree(tree, tree.objects[control - first], dTop: dTop, dLeft: dLeft);
    }
  }
}
