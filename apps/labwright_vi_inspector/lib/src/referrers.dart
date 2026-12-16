import 'dart:isolate';
import 'dart:typed_data';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'row_values.dart';

typedef Referrer = ({LwTable table, int row, int field});

const int _fieldBits = 16;
const int _fieldMask = 0xffff;
const int _spanLenAt = 4;

final class ReferrerIndex {
  ReferrerIndex(this.offsets, this.sources, this.rows);
  final Int32List offsets;
  final Int32List sources;
  final Int32List rows;

  int count(int row) =>
      row + 1 < offsets.length ? offsets[row + 1] - offsets[row] : 0;

  List<Referrer> of(int row) => [
    if (row + 1 < offsets.length)
      for (var k = offsets[row]; k < offsets[row + 1]; k++)
        (
          table: LwTable.values[sources[k] >> _fieldBits],
          row: rows[k],
          field: sources[k] & _fieldMask,
        ),
  ];
}

final Expando<Map<LwTable, Future<ReferrerIndex>>> _indexes = Expando();

Future<ReferrerIndex> referrersOf(LwDocument doc, LwTable target) {
  final byTable = _indexes[doc] ??= {};
  return byTable[target] ??= _offUi(doc.share(), target);
}

Future<ReferrerIndex> _offUi(LwSharedDocument shared, LwTable target) =>
    Isolate.run(() {
      final inner = LwDocument.receive(shared);
      try {
        return buildReferrers(inner, target);
      } finally {
        inner.dispose();
      }
    });

bool _mayRefer(LwFieldInfo f, LwTable target) =>
    (f.type == LwFieldType.row || f.type == LwFieldType.rows) &&
        f.refers == target ||
    f.cases.any(
      (c) =>
          c.refers == target &&
          (c.type == LwFieldType.row || c.type == LwFieldType.rows),
    ) ||
    f.otherwise == 'selected_table_row';

ReferrerIndex buildReferrers(LwDocument doc, LwTable target) {
  final targetLen = doc.rowsOf(target).length;
  final targets = <int>[], sources = <int>[], rows = <int>[];
  for (final info in lwDescription.tables) {
    final table = info.table;
    if (info.layerName == 'catalog' || table == LwTable.extents) continue;
    final candidates = [
      for (final (i, f) in info.fields.indexed)
        if (_mayRefer(f, target)) i,
    ];
    if (candidates.isEmpty) continue;
    final rowsOf = doc.rowsOf(table);
    final data = ByteData.sublistView(rowsOf.rowBytes);
    final size = table.rowSize;
    for (final i in candidates) {
      final f = info.fields[i];
      final source = table.index << _fieldBits | i;
      final selector = fieldNamed(info, f.selector);
      for (var r = 0; r < rowsOf.length; r++) {
        var type = f.type;
        var refers = f.refers;
        if (selector != null) {
          final value = rawField(rowsOf.rowBytes, size, r, selector);
          final chosen = f.cases
              .where((c) => value & c.mask == c.value)
              .firstOrNull;
          if (chosen != null) {
            type = chosen.type;
            refers = chosen.refers;
          } else if (f.otherwise == 'selected_table_row' &&
              value < LwTable.values.length) {
            type = LwFieldType.row;
            refers = LwTable.values[value];
          } else {
            continue;
          }
        }
        if (refers != target) continue;
        final at = r * size + f.offset;
        if (type == LwFieldType.row) {
          final v = data.getUint32(at, Endian.host);
          if (v < targetLen) {
            targets.add(v);
            sources.add(source);
            rows.add(r);
          }
        } else if (type == LwFieldType.rows) {
          final first = data.getUint32(at, Endian.host);
          final count = data.getUint32(at + _spanLenAt, Endian.host);
          for (var v = first; v < first + count && v < targetLen; v++) {
            targets.add(v);
            sources.add(source);
            rows.add(r);
          }
        }
      }
    }
  }
  final offsets = Int32List(targetLen + 1);
  for (final t in targets) {
    offsets[t + 1]++;
  }
  for (var t = 0; t < targetLen; t++) {
    offsets[t + 1] += offsets[t];
  }
  final fill = Int32List.fromList(offsets);
  final outSources = Int32List(targets.length),
      outRows = Int32List(targets.length);
  for (var k = 0; k < targets.length; k++) {
    final at = fill[targets[k]]++;
    outSources[at] = sources[k];
    outRows[at] = rows[k];
  }
  return ReferrerIndex(offsets, outSources, outRows);
}
