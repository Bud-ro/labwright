@Tags(['corpus'])
library;

import 'dart:io';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:test/test.dart';

import 'corpus.dart';

void main() {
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
