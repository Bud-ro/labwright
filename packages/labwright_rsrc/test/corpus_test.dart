@Tags(['corpus'])
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_rsrc/src/native.dart';
import 'package:test/test.dart';

import 'corpus.dart';

const _wordBits = 32;
const _rowsCountAt = 4;

Object? describedField(LwTableInfoStruct info, ByteData data, int i, int f) {
  final field = info.fields[f];
  final at = i * info.rowSize + field.offset;
  int unsigned() => switch (field.size) {
    1 => data.getUint8(at),
    2 => data.getUint16(at, Endian.host),
    4 => data.getUint32(at, Endian.host),
    _ => data.getUint64(at, Endian.host),
  };
  return switch (LwFieldType.of(field.type)) {
    LwFieldType.i16 => data.getInt16(at, Endian.host),
    LwFieldType.i32 => data.getInt32(at, Endian.host),
    LwFieldType.i64 => data.getInt64(at, Endian.host),
    LwFieldType.f32 => data.getFloat32(at, Endian.host),
    LwFieldType.f64 => data.getFloat64(at, Endian.host),
    LwFieldType.span ||
    LwFieldType.undecoded ||
    LwFieldType.classed ||
    LwFieldType.text => data.getUint32(at, Endian.host) << _wordBits | data.getUint32(at + _rowsCountAt, Endian.host),
    LwFieldType.rows => (data.getUint32(at, Endian.host), data.getUint32(at + _rowsCountAt, Endian.host)),
    LwFieldType.bool => unsigned() != 0,
    _ => unsigned(),
  };
}

bool _same(Object? a, Object? b) => a == b || (a is double && b is double && a.isNaN && b.isNaN);

({int documents, int fields, List<String> mismatches}) readEverything(List<String> paths) {
  var documents = 0;
  var fields = 0;
  final mismatches = <String>[];
  void walk(RsrcDocument doc, String path) {
    documents++;
    for (final table in LwTable.values.where((t) => t.layer != LwLayer.catalogue)) {
      final rows = doc.rowsOf(table);
      final width = rows.fieldNames.length;
      final info = lwDescribe(table.index).ref;
      final data = ByteData.sublistView(rows.rowBytes);
      for (var i = 0; i < rows.length; i++) {
        for (var f = 0; f < width; f++) {
          fields++;
          final got = rows.field(i, f);
          final want = describedField(info, data, i, f);
          if (!_same(got, want) && mismatches.length < _reported) {
            mismatches.add('$path ${table.name}[$i].${rows.fieldNames[f]}: $got, described $want');
          }
        }
      }
    }
    for (var s = 0; s < doc.sections.length; s++) {
      if (doc.sections[s].bodyTable == LwTable.files) {
        final inner = doc.open(s);
        walk(inner, '$path/$s');
        inner.dispose();
      }
    }
  }

  for (final path in paths) {
    final RsrcDocument doc;
    try {
      doc = RsrcDocument.parse(File(path).readAsBytesSync());
    } on RsrcException catch (e) {
      if (e.status != LwStatus.notRsrc && e.status != LwStatus.noFileInside) mismatches.add('$path: ${e.status.name}');
      continue;
    }
    walk(doc, path);
    doc.dispose();
  }
  return (documents: documents, fields: fields, mismatches: mismatches);
}

const _reported = 20;

void main() {
  test('every field of every row of every table of every corpus file reads as its description says', () async {
    final files = corpusViFiles();
    final workers = Platform.numberOfProcessors;
    final chunks = [
      for (var w = 0; w < workers; w++) [for (var i = w; i < files.length; i += workers) files[i]],
    ];
    final parts = await Future.wait([for (final chunk in chunks) Isolate.run(() => readEverything(chunk))]);
    final mismatches = [for (final p in parts) ...p.mismatches];
    expect(mismatches, isEmpty);
    expect(parts.fold(0, (n, p) => n + p.documents), greaterThan(0));
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('rowsBy finds the rows of a sorted field that a scan finds, and a sub-VI node reads its link by case', () {
    final what = lwDescribeTable(LwTable.nodes).fields.firstWhere((f) => f.name == 'what');
    expect(what.selector, 'kind');
    expect(what.cases.map((c) => c.refers), contains(LwTable.links));
    for (final path in corpusViFiles().take(_sampled)) {
      final RsrcDocument doc;
      try {
        doc = RsrcDocument.parse(File(path).readAsBytesSync());
      } on RsrcException {
        continue;
      }
      final nodes = doc.nodes;
      for (final n in nodes.rows) {
        final (:first, :count) = nodes.rowsBy('object', n.object);
        expect(
          [for (var i = first; i < first + count; i++) i],
          [
            for (var i = 0; i < nodes.length; i++)
              if (nodes.object(i) == n.object) i,
          ],
        );
        expect(n.whatLink?.rowIndex, n.kind == LwNodeKind.subVi && n.what != lwNone ? n.what : null);
      }
      doc.dispose();
    }
  });
}

const _sampled = 40;
