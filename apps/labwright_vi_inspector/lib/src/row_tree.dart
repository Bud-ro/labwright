import 'dart:isolate';
import 'dart:typed_data';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'heap_context.dart';
import 'row_values.dart';

const int _none = -1;
const int _spanLenAt = 4;

final class HeapOutline {
  HeapOutline(this.first, this.parents, this.objects);
  final int first;
  final Int32List parents;
  final Int32List objects;

  bool holds(int record) => record >= first && record < first + parents.length;

  int parentOf(int record) => holds(record) ? parents[record - first] : _none;

  int objectOf(int record) => holds(record) ? objects[record - first] : _none;
}

HeapOutline buildHeapOutline(LwDocument doc, int heap) {
  final records = doc.records;
  final first = doc.heaps.recordsFirst(heap);
  final count = doc.heaps.recordsCount(heap);
  final parents = Int32List(count)..fillRange(0, count, _none);
  final objects = Int32List(count)..fillRange(0, count, _none);
  final open = <int>[];
  for (var r = first; r < first + count; r++) {
    while (open.isNotEmpty && records.end(open.last) <= r) {
      open.removeLast();
    }
    parents[r - first] = open.isEmpty ? _none : open.last;
    if (records.end(r) > r + 1) open.add(r);
  }
  final o = doc.objects;
  for (var k = 0; k < o.length; k++) {
    final r = o.record(k);
    if (r >= first && r < first + count) objects[r - first] = k;
  }
  return HeapOutline(first, parents, objects);
}

final Expando<Map<int, Future<HeapOutline>>> _outlines = Expando();

Future<HeapOutline> heapOutlineOf(LwDocument doc, int heap) {
  final byHeap = _outlines[doc] ??= {};
  return byHeap[heap] ??= _offUi(doc.share(), heap);
}

Future<HeapOutline> _offUi(LwSharedDocument shared, int heap) =>
    Isolate.run(() {
      final inner = LwDocument.receive(shared);
      try {
        return buildHeapOutline(inner, heap);
      } finally {
        inner.dispose();
      }
    });

sealed class TreeNode {
  const TreeNode();
  int get key;
}

final class RowNode extends TreeNode {
  const RowNode(this.table, this.row);
  final LwTable table;
  final int row;
  @override
  int get key => table.index << 32 | row;
  @override
  bool operator ==(Object other) =>
      other is RowNode && other.table == table && other.row == row;
  @override
  int get hashCode => key.hashCode;
}

final class RunNode extends TreeNode {
  const RunNode(
    this.owner,
    this.ownerRow,
    this.field,
    this.table,
    this.first,
    this.count,
  );
  final LwTable owner;
  final int ownerRow;
  final int field;
  final LwTable table;
  final int first;
  final int count;
  @override
  int get key => 1 << 60 | owner.index << 48 | field << 32 | ownerRow;
  @override
  bool operator ==(Object other) => other is RunNode && other.key == key;
  @override
  int get hashCode => key.hashCode;
}

typedef TreeLine = ({TreeNode node, int depth});

List<TreeNode> childrenOf(LwDocument doc, TreeNode node) => switch (node) {
  RowNode(table: LwTable.records, :final row) => _scoped(
    doc,
    row + 1,
    doc.records.end(row),
  ),
  RowNode(:final table, :final row) => _runsOf(doc, table, row),
  RunNode(table: LwTable.records, :final first, :final count) => _scoped(
    doc,
    first,
    first + count,
  ),
  RunNode(:final table, :final first, :final count) => [
    for (var r = first; r < first + count; r++) RowNode(table, r),
  ],
};

List<TreeNode> _scoped(LwDocument doc, int from, int to) {
  final records = doc.records;
  final out = <TreeNode>[];
  for (var r = from; r < to; r = records.end(r) > r ? records.end(r) : r + 1) {
    out.add(RowNode(LwTable.records, r));
  }
  return out;
}

List<TreeNode> _runsOf(LwDocument doc, LwTable table, int row) {
  final rows = doc.rowsOf(table);
  if (row >= rows.length) return const [];
  final data = ByteData.sublistView(rows.rowBytes);
  final out = <TreeNode>[];
  final fields = lwDescribeTable(table).fields;
  for (final (i, f) in fields.indexed) {
    if (f.type != LwFieldType.rows || f.refers == null) continue;
    final at = row * table.rowSize + f.offset;
    final count = data.getUint32(at + _spanLenAt, Endian.host);
    if (count == 0) continue;
    out.add(
      RunNode(table, row, i, f.refers!, data.getUint32(at, Endian.host), count),
    );
  }
  return out;
}

bool hasChildren(LwDocument doc, TreeNode node) => switch (node) {
  RowNode(table: LwTable.records, :final row) => doc.records.end(row) > row + 1,
  RowNode(:final table, :final row) => _runsOf(doc, table, row).isNotEmpty,
  RunNode() => true,
};

List<TreeLine> flatten(LwDocument doc, TreeNode root, Set<int> expanded) {
  final out = <TreeLine>[];
  void walk(TreeNode node, int depth) {
    out.add((node: node, depth: depth));
    if (!expanded.contains(node.key)) return;
    for (final c in childrenOf(doc, node)) {
      walk(c, depth + 1);
    }
  }

  walk(root, 0);
  return out;
}

String lineText(LwDocument doc, TreeNode node, HeapOutline? outline) =>
    switch (node) {
      RowNode(table: LwTable.records, :final row) => _recordLine(
        doc,
        row,
        outline,
      ),
      RowNode(:final table, :final row) => titleOf(doc, table, row),
      RunNode(
        :final owner,
        :final field,
        :final table,
        :final first,
        :final count,
      ) =>
        '${lwDescribeTable(owner).fields[field].name}: ${tableName(table)}'
            ' #$first${count == 1 ? '' : ' … #${first + count - 1}'} · $count',
    };

String _recordLine(LwDocument doc, int record, HeapOutline? outline) {
  final o = outline?.objectOf(record) ?? _none;
  if (o != _none) return 'object · ${objectName(doc, o)}';
  return recordName(doc, record);
}
