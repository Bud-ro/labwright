import 'dart:ffi';

import '../block_tag.dart';
import '../container.dart' show fourCcWord;
import '../doc/vi_doc.dart';
import '../generated/doc_tables.dart';
import 'cell_doc.dart';
import 'heap_descent.dart';
import 'heap_rows.dart';

enum CellSource { heaps, image }

const int _minHeapBody = 6;

final List<(HeapKind, int)> _heapTags = [
  (HeapKind.blockDiagram, fourCcWord(BlockTag.bdhb.tag)),
  (HeapKind.frontPanel, fourCcWord(BlockTag.fphb.tag)),
];

void _leaves(CellSlots cells, int at, int count, List<int> into) {
  final slot = cells[at >> cellShift];
  var w = (at & cellMask) * cellWords;
  for (var i = 0; i < count; i++, w += cellWords) {
    if (cellKindOf(slot[w]) == CellKind.chunk.index) {
      _leaves(cells, slot[w + 1], slot[w + 2], into);
    } else {
      into.add(at + i);
    }
  }
}

int _child(CellSlots cells, int parent, int index) {
  final slot = cells[parent >> cellShift], w = (parent & cellMask) * cellWords;
  return slot[w + 1] + index;
}

List<int> _childrenOf(CellSlots cells, int parent) {
  final slot = cells[parent >> cellShift], w = (parent & cellMask) * cellWords;
  final into = <int>[];
  _leaves(cells, slot[w + 1], slot[w + 2], into);
  return into;
}

List<int> _sectionBodies(CellSlots cells, int image) {
  final bodies = <int>[];
  for (final block in _childrenOf(cells, _child(cells, image, ImageChild.blocks.index))) {
    for (final section in _childrenOf(cells, _child(cells, block, BlockChild.sections.index))) {
      bodies.add(_child(cells, section, SectionChild.body.index));
    }
  }
  return bodies;
}

bool _isImage(CellSlots cells, int at) =>
    cellKindOf(cells[at >> cellShift][(at & cellMask) * cellWords]) == CellKind.image.index;

DocTables cellHeapTables(ViDoc doc, CellSource source) {
  final native = doc.tables, sections = native.section;
  final cells = source == CellSource.image ? CellDoc.parse(doc.file) : CellDoc.empty();
  try {
    var image = source == CellSource.image;
    if (image) {
      cells.bind();
      image = _isImage(cells.cellSlots, cells.root);
    }
    final heaps = <(int, HeapKind, int)>[];
    final viewed = doc.sections;
    for (final (kind, tag) in _heapTags) {
      for (var row = 0; row < sections.length; row++) {
        if (sections.tag[row] != tag || sections.bodyLen[row] < _minHeapBody) continue;
        heaps.add((image ? row : cells.addHeap(viewed[row].bytes), kind, row));
      }
    }
    cells.bind();
    final bodies = image ? _sectionBodies(cells.cellSlots, cells.root) : null;
    final descent = HeapDescent(cells.cellSlots, cells.byteSlots);
    for (final (at, kind, row) in heaps) {
      descent.heap(bodies == null ? at : bodies[at], kind, row);
    }
    final tables = descent.tables(native);
    heapBlobs[tables] = descent.blobs.view();
    return tables;
  } finally {
    cells.dispose();
  }
}
