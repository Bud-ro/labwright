/// The passes over a finished [HeapObjectTree] both heaps share: [rebaseLabelBounds],
/// [bubbleItemsToControls], [bubbleHelpText], [shiftSubtree] and [reanchorScrolledControls].
library;

import 'dart:math';

import 'heap_object.dart';

/// Re-bases every label's absolute bounds on its owner's, since a label's bounds record is
/// relative to the owner rather than the enclosing origin.
void rebaseLabelBounds<T extends HeapObject>(HeapObjectTree<T> tree) {
  for (final object in tree.objects) {
    if (!object.isTextLabel) continue;
    final local = object.bounds;
    final ownerAbs = tree.parentOf(object)?.absBounds;
    if (local != null && ownerAbs != null) object.absBounds = local.shift(ownerAbs.top, ownerAbs.left);
  }
}

/// Copies enum and ring items up to the nearest control terminal, at most twelve levels up.
void bubbleItemsToControls<T extends HeapObject>(HeapObjectTree<T> tree) {
  for (final object in tree.objects) {
    if (object.items.isEmpty) continue;
    var depth = 0;
    for (var po = tree.parentOf(object); po != null && depth < 12; po = tree.parentOf(po), depth++) {
      if (po.isControlTerminal) {
        if (po.items.isEmpty) po.items = object.items;
        break;
      }
    }
  }
}

/// Copies an unbounded object's help text up to its nearest bounded ancestor.
void bubbleHelpText<T extends HeapObject>(HeapObjectTree<T> tree) {
  for (final object in tree.objects) {
    final helpText = object.helpText;
    if (helpText == null || helpText.isEmpty || object.hasAbsBounds) continue;
    for (var po = tree.parentOf(object); po != null; po = tree.parentOf(po)) {
      if (po.hasAbsBounds) {
        po.helpText ??= helpText;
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
  T? paneOf(T object) {
    for (var po = tree.parentOf(object); po != null; po = tree.parentOf(po)) {
      if (po.isPane) return po;
      if (po.isControlTerminal || po.bounds != null) return null;
    }
    return null;
  }

  final groups = <T, List<T>>{};
  for (final object in tree.objects) {
    if (!object.isControlTerminal || object.bounds == null || object.absBounds == null) continue;
    final pane = paneOf(object);
    if (pane != null) (groups[pane] ??= <T>[]).add(object);
  }

  for (final MapEntry(key: pane, value: controls) in groups.entries) {
    final paneAbs = pane.absBounds;
    if (paneAbs == null) continue;
    final minTop = controls.map((c) => c.bounds!.top).reduce(min);
    final minLeft = controls.map((c) => c.bounds!.left).reduce(min);
    for (final control in controls) {
      final newTop = paneAbs.top + (control.bounds!.top - minTop);
      final newLeft = paneAbs.left + (control.bounds!.left - minLeft);
      shiftSubtree(tree, control, dTop: newTop - control.absBounds!.top, dLeft: newLeft - control.absBounds!.left);
    }
  }
}
