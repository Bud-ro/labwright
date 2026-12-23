@Tags(['corpus'])
library;

import 'dart:io';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:test/test.dart';

import 'corpus.dart';

void main() {
  test('rowsBy finds the rows of a sorted field that a scan finds', () {
    final what = lwDescribeTable(LwTable.nodes).fields.firstWhere((f) => f.name == 'what');
    expect(what.selector, 'kind');
    expect(what.cases.map((c) => c.refers), contains(LwTable.links));
    for (final path in corpusViFiles().take(_sampled)) {
      final LwDocument doc;
      try {
        final bytes = File(path).readAsBytesSync();
        doc = path.toLowerCase().endsWith('.png') ? LwDocument.parsePng(bytes) : LwDocument.parse(bytes);
      } on LwException {
        continue;
      }
      final nodes = doc.nodes;
      for (var n = 0; n < nodes.length; n++) {
        final (:first, :count) = nodes.rowsByObject(nodes.object(n));
        expect(
          [for (var i = first; i < first + count; i++) i],
          [
            for (var i = 0; i < nodes.length; i++)
              if (nodes.object(i) == nodes.object(n)) i,
          ],
        );
      }
      doc.dispose();
    }
  });
}

const _sampled = 40;
