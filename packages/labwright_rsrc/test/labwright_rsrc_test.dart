import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/edit.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_rsrc/testing.dart';
import 'package:test/test.dart';

Uint8List fixture() => rsrcImage([
  FixtureSection('STRG', counted('A description')),
  FixtureSection('TITL', pascal('Caf\xe9 \x80 window')),
  FixtureSection('XTXT', latin1.encode('opaque bytes'), id: 3, name: 'a name'),
]);

String sectionLine(LwDocument doc) => [
  for (var i = 0; i < doc.sections.length; i++)
    '${lwFourccText(doc.sections.tag(i))}:${doc.sections.id(i)}:${doc.sections.bodyTable(i)?.name}:'
        '"${doc.text(doc.sections.name(i))}"',
].join(' ');

String textLine(LwDocument doc) => [
  for (var i = 0; i < doc.textBlocks.length; i++)
    '${doc.textBlocks.form(i).name}:"${doc.text(doc.textBlocks.text(i))}"',
].join(' ');

String Function() readThere(LwSharedDocument shared) => () {
  final there = LwDocument.receive(shared);
  final line = sectionLine(there);
  there.dispose();
  return line;
};

void main() {
  late Uint8List bytes;
  late LwDocument doc;
  setUp(() {
    bytes = fixture();
    doc = LwDocument.parse(bytes);
  });
  tearDown(() => doc.dispose());

  test('a parsed file gives its tables by name', () {
    expect(
      '${lwFourccText(doc.file.kind(0))} ${lwFourccText(doc.file.creator(0))} ${sectionLine(doc)}',
      'LVIN LBVW STRG:0:textBlocks:"" TITL:0:textBlocks:"" XTXT:3:opaques:"a name"',
    );
  });

  test('every table is described with its fields as the library states them', () {
    final sections = lwDescribeTable(LwTable.sections);
    expect(
      (sections.tableName, sections.name, sections.layer, sections.rowSize),
      ('section', 'lw_section', LwLayer.stored, LwSectionRows.rowSize),
    );
    expect(sections.fields.map((f) => f.name), [
      'tag',
      'id',
      'name',
      'data_order',
      'name_order',
      'compressed',
      'body_table',
      'body',
    ]);
    final name = sections.fields.firstWhere((f) => f.name == 'name');
    expect((name.type, name.refers), (LwFieldType.text, LwTable.utf8Texts));
    final body = lwDescribeTable(LwTable.opaques).fields.single;
    expect(body.type, LwFieldType.undecoded);
    final ends = lwDescribeTable(LwTable.wires).fields.firstWhere((f) => f.name == 'ends');
    expect((ends.type, ends.refers), (LwFieldType.rows, LwTable.wireEnds));
  });

  test('a text that is not ASCII reads as its row of utf8Texts', () {
    expect(textLine(doc), 'counted:"A description" pascal:"Café € window"');
    expect(doc.summary.textEncoding(0), LwTextEncoding.windows1252);
    expect(doc.utf8Texts.source(0), doc.textBlocks.text(1));
    expect(utf8.decode(doc.bytes(doc.utf8Texts.utf8(0))), 'Café € window');
  });

  test('the bytes of a derived row are readable before any text is converted', () {
    expect(utf8.decode(doc.bytes(doc.utf8Texts.utf8(0))), 'Café € window');
  });

  test('views handed out stay readable after their document is disposed', () {
    final other = LwDocument.parse(bytes);
    final sections = other.sections;
    final rowBytes = other.textBlocks.rowBytes;
    final opaque = other.bytes(other.opaques.bytes(0));
    other.dispose();
    expect(() => other.pool, throwsStateError);
    expect(lwFourccText(sections.tag(2)), 'XTXT');
    expect(rowBytes.lengthInBytes, 2 * LwTextBlockRows.rowSize);
    expect(latin1.decode(opaque), 'opaque bytes');
    expect((doc.edit()..replace(sections)).commit(), isA<LwCommitted>());
  });

  test('bytes are a view into the pool', () {
    final span = doc.opaques.bytes(0);
    final view = doc.bytes(span);
    expect([view.offsetInBytes, view.buffer.lengthInBytes], [span.at, doc.pool.lengthInBytes]);
    expect(latin1.decode(view), 'opaque bytes');
  });

  test('table views are typed data over the document', () {
    expect(identical(doc.sections, doc.sections), isTrue);
    expect(doc.textBlocks.rowBytes.lengthInBytes, doc.textBlocks.length * LwTextBlockRows.rowSize);
  });

  test('find returns the row whose key matches', () {
    expect(doc.sections.find(tag: lwFourccOf('XTXT'), id: 3), 2);
    expect(doc.sections.find(tag: 0, id: 0), lwNone);
  });

  test('the inflated emission is the file, and the stored one parses to it', () {
    expect(doc.emit(LwEmitForm.inflated), bytes);
    final again = LwDocument.parse(doc.emit());
    expect(again.emit(LwEmitForm.inflated), bytes);
    again.dispose();
  });

  test('bytes that are not a file are refused with a status', () {
    expect(
      () => LwDocument.parse(Uint8List.fromList(latin1.encode('not a file'))),
      throwsA(isA<LwException>().having((e) => e.status, 'status', LwStatus.notRsrc)),
    );
  });

  test('an identity edit commits and emits the same file', () {
    final edit = doc.edit()..replace(LwTextBlockBuilder.of(doc.textBlocks));
    final commit = edit.commit();
    expect(commit, isA<LwCommitted>());
    final next = (commit as LwCommitted).document;
    expect(next.emit(LwEmitForm.inflated), bytes);
    next.dispose();
  });

  test('an edit that replaces one row writes the new text and leaves the base untouched', () {
    final edit = doc.edit();
    final span = edit.addBytes(Uint8List.fromList(latin1.encode('Changed')));
    edit.replace(LwTextBlockBuilder.of(doc.textBlocks)..setText(0, span));
    final next = (edit.commit() as LwCommitted).document;
    expect(textLine(LwDocument.parse(next.emit())), 'counted:"Changed" pascal:"Café € window"');
    expect(textLine(doc), 'counted:"A description" pascal:"Café € window"');
    next.dispose();
  });

  test('an edit that names a row out of range is refused with its rule', () {
    final edit = doc.edit()..replace(LwTextBlockBuilder.of(doc.textBlocks)..setSection(0, doc.sections.length));
    final commit = edit.commit();
    expect(commit, isA<LwRefused>());
    final refusal = (commit as LwRefused).refusal;
    expect('${refusal.table?.name} ${refusal.row} ${refusal.rule.name}', 'textBlocks 0 rowRange');
  });

  test('a builder sets a field the rows do not read', () {
    final history = LwHistoryBuilder(1)..setZero12(0, 0x01020304);
    expect(ByteData.sublistView(history.rowBytes).getUint32(16, Endian.host), 0x01020304);
  });

  test('an aborted edit makes nothing', () {
    final edit = doc.edit()..abort();
    expect(edit.commit, throwsStateError);
  });

  test('a disposed document refuses to be read', () {
    final other = LwDocument.parse(bytes)..dispose();
    expect(() => other.sections, throwsStateError);
  });

  test('a document is shared with another isolate and read there', () async {
    final shared = doc.share();
    final line = await Isolate.run(readThere(shared));
    expect(line, sectionLine(doc));
  });

  test('a document parsed in another isolate is received here', () async {
    final shared = await Isolate.run(() => LwDocument.parse(fixture()).share());
    final received = LwDocument.receive(shared);
    expect(sectionLine(received), sectionLine(doc));
    received.dispose();
  });

  test('the catalogs are read without a document', () {
    final tags = LwCatalog.tags;
    final tag = tags.find(LwTag.lvsr.value);
    expect('${tags.name(tag)} ${tags.bodyTable(LwTag.lvsr.row)?.name}', 'LVSR saveRecords');
    expect(lwDescribeTable(LwTable.sections).fields.first.name, 'tag');
  });

  test('each identifier names the catalog row of its key, and a key the catalog lacks names none', () {
    for (final v in LwTag.values) {
      expect((LwTag.of(v.value), LwCatalog.tags.tag(v.row)), (v, v.value));
    }
    for (final v in LwDiagramClass.values) {
      expect(
        (LwDiagramClass.of(v.value), LwCatalog.classes.code(v.row), LwCatalog.classes.heap(v.row)),
        (v, v.value, LwHeapKind.diagram),
      );
    }
    for (final v in LwPanelClass.values) {
      expect(
        (LwPanelClass.of(v.value), LwCatalog.classes.code(v.row), LwCatalog.classes.heap(v.row)),
        (v, v.value, LwHeapKind.panel),
      );
    }
    for (final v in LwAttribute.values) {
      expect(
        (LwAttribute.of(v.space, v.value), LwCatalog.attributes.id(v.row), LwCatalog.attributes.idSpace(v.row)),
        (v, v.value, v.space),
      );
    }
    for (final v in LwTypeCode.values) {
      expect((LwTypeCode.of(v.value), LwCatalog.typeCodes.code(v.row)), (v, v.value));
    }
    for (final v in LwRefnumKind.values) {
      expect((LwRefnumKind.of(v.value), LwCatalog.refnumKinds.code(v.row)), (v, v.value));
    }
    for (final v in LwMeasureFlavor.values) {
      expect((LwMeasureFlavor.of(v.value), LwCatalog.measureFlavors.code(v.row)), (v, v.value));
    }
    for (final v in LwPrimitive.values) {
      expect((LwPrimitive.of(v.value), LwCatalog.primitives.id(v.row)), (v, v.value));
    }
    expect([LwTag.of(lwFourccOf('XTXT')), LwPrimitive.of(0), LwAttribute.of(LwIdSpace.token, 0)], [null, null, null]);
  });

  test('the embedded catalog finds each catalog row by the key the library packs', () {
    final classes = LwCatalog.classes, attributes = LwCatalog.attributes;
    for (var k = 0; k < classes.length; k++) {
      final key = classes.code(k) | classes.heap(k).value << 16;
      expect(lwCatalogRow(LwTable.classes, key)?['name'], classes.name(k));
    }
    for (var k = 0; k < attributes.length; k++) {
      final key = attributes.id(k) | attributes.idSpace(k).value << 16;
      expect(lwCatalogRow(LwTable.attributes, key)?['name'], attributes.name(k));
    }
    expect(lwCatalogRow(LwTable.tags, LwTag.lvsr.value)?['body_table'], 'save_record');
    expect(lwCatalogRow(LwTable.typeCodes, 0x100), isNull);
  });

  test('flag enumerations combine', () {
    final flags = LwDrawFlags.disabled | LwDrawFlags.hollow;
    expect([flags.has(LwDrawFlags.hollow), flags.has(LwDrawFlags.glyph)], [true, false]);
  });
}
