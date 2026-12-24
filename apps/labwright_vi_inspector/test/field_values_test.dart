import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/byte_map.dart';
import 'package:labwright_vi_inspector/src/heap_context.dart';
import 'package:labwright_vi_inspector/src/referrers.dart';
import 'package:labwright_vi_inspector/src/row_values.dart';
import 'package:labwright_vi_inspector/src/row_tree.dart';
import 'package:labwright_vi_inspector/src/rsrc_facts.dart';

import 'rsrc_fixture.dart';
import 'util.dart';

FieldView _view(LwDocument doc, LwTable table, int row, String name) {
  final index = lwDescribeTable(table).fields.indexWhere((f) => f.name == name);
  return fieldView(doc, doc.rowsOf(table), row, index);
}

int _objectOf(LwDocument doc, int oid) => Iterable<int>.generate(
  doc.objects.length,
).firstWhere((o) => doc.objects.oid(o) == oid);

String _field(LwDocument doc, LwTable table, int row, String name) =>
    _view(doc, table, row, name).text;

String _place(LwDocument doc, int extent) {
  final table = doc.extents.table(extent)!;
  final field = doc.extents.fieldIndex(extent);
  return '${tableName(table)}.${field == lwNoField ? '' : lwDescribeTable(table).fields[field].name}';
}

String _referrer(Referrer r) =>
    '${tableName(r.table)}.${lwDescribeTable(r.table).fields[r.field].name}';

const int _opaqueBytes = 12;
const int _unknownId = 0x2f7;

void main() {
  final doc = LwDocument.parse(
    rsrcImage([
      FixtureSection(
        'BDHb',
        heapBody([
          ...open(0x50, 1),
          ...bounds(10, 20, 30, 40),
          ...caption('Hi'),
          ...countedRecord(_unknownId, [1, 2, 3]),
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
      FixtureSection('XOPQ', List.filled(_opaqueBytes, 1)),
    ]),
  );
  final records = [for (var r = 0; r < doc.records.length; r++) r];
  final objectRecord = records.firstWhere(
    (r) => doc.records.shape(r) == LwRecordShape.object,
  );
  final captionRecord = records.firstWhere(
    (r) =>
        doc.records.shape(r) == LwRecordShape.bytes &&
        doc.records.id(r) == 0x22,
  );
  final unknownRecord = records.firstWhere(
    (r) => doc.records.id(r) == _unknownId,
  );
  final map = DocumentMap.of(doc);
  final vers = [
    for (var s = 0; s < doc.sections.length; s++) s,
  ].firstWhere((s) => doc.sectionTag(s) == 'vers');

  test('an enumeration shows the name of its value, a table its name', () {
    expect(_field(doc, LwTable.records, objectRecord, 'shape'), 'object');
    expect(_field(doc, LwTable.sections, 0, 'body_table'), 'heap');
  });

  test(
    'a row reference links its table, and a selected row the table its selector names',
    () {
      final section = _view(doc, LwTable.heaps, 0, 'section');
      expect(
        (section.text, section.table, section.first, section.count),
        ('section #0', LwTable.sections, 0, 1),
      );
      final body = _view(doc, LwTable.sections, 0, 'body');
      expect(
        (body.text, body.table, body.chosen),
        ('heap #0', LwTable.heaps, null),
      );
    },
  );

  test(
    'a selected field is read as the case its selector picks, and names the value that chose it',
    () {
      final value = _view(doc, LwTable.records, captionRecord, 'value');
      expect(
        (value.text, value.chosen?.when, value.selectorValue),
        ('2 bytes: 48 69', 'bytes', LwRecordShape.bytes.value),
      );
      expect(_field(doc, LwTable.records, objectRecord, 'value'), '1');
    },
  );

  test(
    'a catalog key names its catalog row, the selector giving the next key part',
    () {
      final object = _objectOf(doc, 1);
      final code = _view(doc, LwTable.objects, object, 'class_code');
      expect(code.text, startsWith('${doc.className(object)} · '));
      expect(code.note, contains('role: '));
      expect(
        _view(doc, LwTable.sections, 0, 'tag').note,
        contains(tagDoc(lwFourccOf('BDHb'))!),
      );
    },
  );

  test(
    'a version word reads as its version, and a text as its characters with its length',
    () {
      final version = _view(doc, LwTable.versions, 0, 'version');
      expect(
        (version.text, version.field.meaning),
        ('8.5 release build 2', LwFieldMeaning.versionWord),
      );
      expect(
        _field(doc, LwTable.versions, 0, 'version_text'),
        '"8.5" · 3 bytes',
      );
    },
  );

  test('what is not understood carries its grade', () {
    final opaque = _view(doc, LwTable.opaques, 0, 'bytes');
    expect(
      (opaque.grade, opaque.text),
      (
        Grade.undecoded,
        '$_opaqueBytes bytes: ${List.filled(_opaqueBytes, '01').take(12).join(' ')}',
      ),
    );
    expect(
      _view(doc, LwTable.records, objectRecord, 'shape').grade,
      Grade.decoded,
    );
    expect(
      fieldValueText(
        doc,
        doc.opaques,
        0,
        lwDescribeTable(LwTable.opaques).fields.single,
      ),
      endsWith('· undecoded'),
    );
  });

  test(
    'a byte maps to the innermost row or field that holds it, and its chain to the file',
    () {
      final body = map.bodies[vers];
      expect(
        [
          for (final x in map.chain(map.innermost(body.end - 2)))
            _place(doc, x),
        ],
        ['file.', 'section.', 'version.', 'version.version_text'],
      );
      expect(
        (map.sectionAt(body.start), body.end - body.start),
        (vers, doc.coverages.inflatedLen(vers)),
      );
    },
  );

  test('the bytes of a span lead to the field that holds them', () {
    final e = map.extentOfSpan(
      _view(doc, LwTable.versions, 0, 'version_text').span!,
    );
    expect(_place(doc, e), 'version.version_text');
  });

  test(
    'undecoded ranges are the undecoded fields and the records the catalog cannot read, as the tally counts',
    () {
      final valueField = lwDescribeTable(
        LwTable.records,
      ).fields.indexWhere((f) => f.name == 'value');
      expect([
        for (final r in map.ranges)
          if (r.grade == Grade.undecoded) r.extent,
      ], contains(map.extentOf(LwTable.records, unknownRecord, valueField)));
      for (final t in map.tallies) {
        expect(t.located, t.undecoded, reason: doc.sectionTag(t.section));
      }
      final first = map.nextRange(-1, Grade.undecoded);
      expect(
        map.nextRange(map.ranges[first].start, Grade.undecoded),
        isNot(first),
      );
    },
  );

  test(
    'a record id names its catalog row in the id space its shape and flags select',
    () {
      final id = _view(doc, LwTable.records, captionRecord, 'id');
      expect(
        (id.text, id.chosen?.also?.when),
        ('caption · 34 (0x22)', 'opcode'),
      );
      expect(
        _view(doc, LwTable.records, unknownRecord, 'id').grade,
        Grade.notInCatalog,
      );
      expect(
        _view(doc, LwTable.records, objectRecord, 'id').grade,
        Grade.decoded,
      );
    },
  );

  test('a range of undecoded bytes says why its bytes count', () {
    expect(
      map.undecodedWhy(LwTable.records, unknownRecord),
      LwUndecodedWhy.attributeNotRead,
    );
    expect(map.undecodedWhy(LwTable.records, captionRecord), isNull);
    expect(
      map.ranges
          .firstWhere(
            (r) => r.grade == Grade.undecoded && r.why == LwUndecodedWhy.field,
          )
          .len,
      _opaqueBytes,
    );
  });

  test('a value whose role is not known carries that grade', () {
    final slot = lwDescription.byCName['lw_link_slot']!;
    final twoWord = slot.values.firstWhere((v) => v.name == 'two_word');
    expect((twoWord.roleUnknown, twoWord.observed), (true, true));
    final flags = lwDescription.byCName['lw_parameter_flags']!;
    expect(
      [
        for (final v in flags.values)
          if (v.roleUnknown) v.name,
      ],
      ['bit9', 'bit10', 'bit15', 'bit16', 'bit17'],
    );
  });

  test('a top-level position links the type it names in its pool', () {
    final typed = LwDocument.parse(
      rsrcImage([
        FixtureSection('VCTP', [
          0, 0, 0, 3, //
          0, 12, 0x40, 0x21, 6, ...'status'.codeUnits, 0,
          0, 11, 0x40, 0x03, 0, 4, ...'code'.codeUnits, 0,
          0, 20, 0x40, 0x50, 0, 2, 0, 0, 0, 1, 9, ...'error out'.codeUnits,
          0, 1, 0, 2,
        ]),
        const FixtureSection('CONP', [0, 1]),
      ]),
    );
    final index = _view(typed, LwTable.typeRefs, 0, 'index');
    final type = typed.typePools.typesFirst(0) + 2;
    expect(
      (index.text, index.table, index.first),
      ('top-level position 1 → type #$type', LwTable.types, type),
    );
    expect(typed.types.code(type), 0x50);
  });

  test('a record sits in the object tree of its heap', () {
    final outline = buildHeapOutline(doc, 0);
    expect(
      (outline.parentOf(captionRecord), outline.objectOf(objectRecord)),
      (objectRecord, _objectOf(doc, 1)),
    );
    expect(recordName(doc, captionRecord), startsWith('bytes 0x22 '));
    expect(recordName(doc, unknownRecord), endsWith('not in catalog'));
  });

  test(
    'what points here lists the rows whose reference fields name the row',
    () {
      expect(
        buildReferrers(doc, LwTable.records).of(captionRecord).map(_referrer),
        contains('heap.records'),
      );
      expect(
        buildReferrers(
          doc,
          LwTable.objects,
        ).of(_objectOf(doc, 1)).map(_referrer),
        isNot(contains('extent.row')),
      );
      expect(
        buildReferrers(doc, LwTable.heaps).of(0).map(_referrer),
        contains('section.body'),
      );
    },
  );

  test('the summary of a doc is its first paragraph', () {
    expect(
      docSummary('One record of a heap.\n\nThe rows are every record.'),
      'One record of a heap.',
    );
  });
}
