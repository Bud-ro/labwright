import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_rsrc/testing.dart';
import 'package:test/test.dart';

import '../tool/gen_binding.dart';

Uint8List fixture() => rsrcImage([
  FixtureSection('STRG', counted('A description')),
  FixtureSection('TITL', pascal('Caf\xe9 window')),
  FixtureSection('XTXT', latin1.encode('opaque bytes'), id: 3, name: 'a name'),
]);

void main() {
  test('the generated binding is what tool/gen_binding.dart writes from the description', () async {
    expect(await formatted(generate()), File(output).readAsStringSync(), reason: 'run dart run tool/gen_binding.dart');
  });

  test('dart:ffi lays out every struct and union as the description gives it', () {
    final described = jsonDecode(File(description).readAsStringSync()) as Map<String, Object?>;
    final sizes = {
      for (final t in (described['types']! as List).cast<Map<String, Object?>>())
        if (t['size'] case final int size) t['name']! as String: size,
    };
    expect(lwStructSizes, sizes);
  });

  test('a parsed file reads its texts as strings and its undecoded resources as bytes', () {
    final file = LwDocument.parse(fixture());
    final doc = file.doc;
    expect(doc.kind, LwDocKind.vi);
    expect(doc.vi!.description, 'A description');
    expect(doc.vi!.frontPanel.windowTitle, 'Café window');
    expect(doc.vi!.blockDiagram.root, isNull);
    expect(
      [for (final r in doc.undecoded) '${ascii.decode(r.tag)}:${r.id}:${r.name}:${latin1.decode(r.body)}'],
      [
        'XTXT:3:a name:opaque bytes',
      ],
    );
    file.release();
  });

  test('emit writes a file that parses to the same document', () {
    final file = LwDocument.parse(fixture());
    final inflated = file.emit(LwDocForm.inflated);
    final again = LwDocument.parse(file.emit(LwDocForm.stored));
    expect(again.emit(LwDocForm.inflated), inflated);
    expect(again.doc.vi!.frontPanel.windowTitle, file.doc.vi!.frontPanel.windowTitle);
    file.release();
    again.release();
  });

  test('emit writes a file the document holds as a file of its own', () {
    final member = rsrcImage([const FixtureSection('LVSR', [], name: 'member.vi')]);
    final llb = LwDocument.parse(rsrcImage([FixtureSection('UCRF', member, id: 2, name: 'member.vi')], kind: 'LVAR'));
    final held = llb.doc.llb!.members.single.doc!;
    final alone = LwDocument.parse(llb.emit(LwDocForm.inflated, of: held));
    expect(alone.doc.vi!.name, 'member.vi');
    expect(alone.emit(LwDocForm.inflated), llb.emit(LwDocForm.inflated, of: held));
    alone.release();
    llb.release();
  });

  test('a document parsed in the background reads on the calling isolate', () async {
    final file = await LwDocument.parseInBackground(fixture());
    expect(file.doc.vi!.frontPanel.windowTitle, 'Café window');
    expect(file.emit(LwDocForm.inflated), LwDocument.parse(fixture()).emit(LwDocForm.inflated));
    file.release();
    await expectLater(
      LwDocument.parseInBackground(Uint8List.fromList(utf8.encode('not a file'))),
      throwsA(isA<LwException>().having((e) => e.status, 'status', LwStatus.notRsrc)),
    );
  });

  test('bytes that are no RSRC file throw', () {
    expect(
      () => LwDocument.parse(Uint8List.fromList(utf8.encode('not a file'))),
      throwsA(isA<LwException>().having((e) => e.status, 'status', LwStatus.notRsrc)),
    );
  });

  test('a flattened value reads as views and writes back its bytes', () {
    final bytes = Uint8List.fromList([0, 0, 0, 1, 0, 10, 0x40, 0x30, 0xff, 0xff, 0xff, 0xff, 1, 0x73, 0, 1, 0, 0]);
    final value = LwFlattenedValue.parse(bytes, LwFlattenedKind.typePool, 0x20008000);
    final pool = value.flattened.typePool!;
    expect([pool.version!.major, pool.types.single.label, pool.top.single], [20, 's', pool.types.single]);
    expect(value.emit(), bytes);
    value.release();
    expect(
      () => LwFlattenedValue.parse(bytes, LwFlattenedKind.variant, 0),
      throwsA(isA<LwException>().having((e) => e.status, 'status', LwStatus.notFlattened)),
    );
  });

  test('a view, a list or bytes read from a document keep the document alive', () {
    final (doc, undecoded, body, files, control) = _held();
    for (var i = 0; i < 1000 && control.target != null; i++) {
      _churn();
    }
    expect(control.target, isNull, reason: 'the garbage collector never ran');
    expect([for (final f in files) f.target != null], [true, true, true]);
    expect(doc.vi!.description, 'A description');
    expect(ascii.decode(undecoded.single.tag), 'XTXT');
    expect(latin1.decode(body), 'opaque bytes');
  });

  test('the catalog gives its rows as views', () {
    final catalog = lwCatalog;
    expect(catalog.primitiveSide, 32);
    expect(catalog.primitives.firstWhere((p) => p.id == 1050).name, 'Add');
    expect(catalog.kinds.firstWhere((k) => k.kind == LwObjectKind.frame).classes, contains(LwObjectClass.frame));
    expect(catalog.typeCodes.firstWhere((c) => c.code == LwTypeCode.cluster).shape, LwTypeShape.cluster);
    expect(LwObjectClass.frame.name, 'frame');
    expect(const LwObjectClass(0x1ff).name, isNull);
  });
}

(LwDoc, List<LwDocResource>, Uint8List, List<WeakReference<LwDocument>>, WeakReference<Object>) _held() {
  final files = [for (var i = 0; i < 3; i++) LwDocument.parse(fixture())];
  return (
    files[0].doc,
    files[1].doc.undecoded,
    files[2].doc.undecoded.single.body,
    [for (final f in files) WeakReference(f)],
    WeakReference(Object()),
  );
}

void _churn() {
  final garbage = [for (var i = 0; i < 10000; i++) Object()];
  if (garbage.isEmpty) throw StateError('unreachable');
}
