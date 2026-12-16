import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/rsrc_facts.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

String _field(LwDocument doc, LwTable table, int row, String name) {
  final field = lwDescribeTable(table).fields.firstWhere((f) => f.name == name);
  return fieldValueText(doc, doc.rowsOf(table), row, field);
}

void main() {
  final doc = LwDocument.parse(
    rsrcImage([
      FixtureSection(
        'BDHb',
        heapBody([
          ...open(0x50, 1),
          ...bounds(10, 20, 30, 40),
          ...caption('Hi'),
          ...close(),
        ]),
      ),
      FixtureSection('vers', [
        0x08,
        0x50,
        0x80,
        0x02,
        0,
        0,
        ...pascal('8.5'),
        0,
      ]),
    ]),
  );
  final objectRecord = [
    for (var r = 0; r < doc.records.length; r++) r,
  ].firstWhere((r) => doc.records.shape(r) == LwRecordShape.object);

  test('an enumeration shows the name of its value, a table its name', () {
    expect(_field(doc, LwTable.records, objectRecord, 'shape'), 'object (0)');
    expect(_field(doc, LwTable.sections, 0, 'body_table'), 'heaps');
  });

  test(
    'a row reference names its table, and a selected row the table its selector names',
    () {
      expect(_field(doc, LwTable.heaps, 0, 'section'), 'sections #0');
      expect(_field(doc, LwTable.sections, 0, 'body'), 'heaps #0');
    },
  );

  test('a selected field is read as the case its selector picks', () {
    expect(
      _field(doc, LwTable.records, objectRecord, 'value'),
      startsWith('1'),
    );
    final bytesRecord = [
      for (var r = 0; r < doc.records.length; r++) r,
    ].firstWhere((r) => doc.records.shape(r) == LwRecordShape.bytes);
    expect(_field(doc, LwTable.records, bytesRecord, 'value'), endsWith('B'));
  });

  test('an empty span shows none, and a set of flags names its bits', () {
    expect(_field(doc, LwTable.heaps, 0, 'rest'), '(none)');
    expect(lwValueText('lw_record_flags', 0), 'none');
    expect(lwValueText('lw_object_flags', 0x9), 'indicator | label_hidden');
    expect(lwValueText('lw_object_flags', 0x2), '0x2');
  });

  test('the summary of a doc is its first paragraph', () {
    expect(
      docSummary('One record of a heap.\n\nThe rows are every record.'),
      'One record of a heap.',
    );
  });
}
