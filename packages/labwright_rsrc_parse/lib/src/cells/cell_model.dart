import 'dart:ffi';
import 'dart:typed_data';

import '../block_tag.dart';
import '../container.dart' show fourCcWord;
import '../doc/vi_doc.dart';
import '../generated/doc_tables.dart';
import 'cell_doc.dart';
import 'object_summary.dart';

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

final Expando<CellDoc> _cellsOfTables = Expando('the cell document whose object summary a table set views');
final Expando<CellDoc> _cellsOfDoc = Expando('the cell document a model built from this document holds');

void releaseCells(ViDoc? doc) {
  if (doc == null) return;
  _cellsOfDoc[doc]?.dispose();
  _cellsOfDoc[doc] = null;
}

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
        if (image) {
          heaps.add((row, kind, row));
        } else {
          cells.addHeap(viewed[row].bytes, row, kind.index);
        }
      }
    }
    final bodies = image ? _sectionBodies(cells.cellSlots, cells.root) : null;
    final refs = Uint32List(heaps.length * HeapRefWord.values.length);
    for (var i = 0; i < heaps.length; i++) {
      final (at, kind, row) = heaps[i];
      final word = i * HeapRefWord.values.length;
      refs[word + HeapRefWord.root.index] = bodies == null ? at : bodies[at];
      refs[word + HeapRefWord.section.index] = row;
      refs[word + HeapRefWord.kind.index] = kind.index;
    }
    final tables = summaryTables(cells.pointer, refs, native);
    _cellsOfTables[tables] = cells;
    _cellsOfDoc[doc] = cells;
    return tables;
  } catch (_) {
    cells.dispose();
    rethrow;
  }
}
