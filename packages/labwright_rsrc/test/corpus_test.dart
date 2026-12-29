@Tags(['corpus'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:test/test.dart';

import 'corpus.dart';

LwDocument? parsed(String path) {
  try {
    return LwDocument.parse(
      File(path).readAsBytesSync(),
      source: path.endsWith('.png') ? LwDocSource.snippet : LwDocSource.rsrc,
    );
  } on LwException {
    return null;
  }
}

/// Every object of a heap.
Iterable<LwObject> objects(LwObject root) sync* {
  yield root;
  for (final child in root.children) {
    yield* objects(child);
  }
}

Iterable<LwObject> diagram(LwDoc doc) => switch (doc.vi?.blockDiagram) {
  final bd? => objects(bd.root),
  null => const [],
};

List<String> sample(int count) {
  final files = corpusViFiles();
  return [for (var i = 0; i < count; i++) files[i * files.length ~/ count]];
}

void main() {
  test('a file of each kind parses to a document of its kind', () {
    final files = corpusViFiles();
    final kinds = <String, LwDocKind>{};
    for (final (extension, kind) in [
      ('.vi', LwDocKind.vi),
      ('.vim', LwDocKind.vi),
      ('.ctl', LwDocKind.control),
      ('.llb', LwDocKind.llb),
      ('.mnu', LwDocKind.menu),
      ('.png', LwDocKind.vi),
    ]) {
      for (final path in files.where((f) => f.toLowerCase().endsWith(extension))) {
        final file = parsed(path);
        if (file == null) continue;
        kinds[extension] = file.doc.kind;
        file.release();
        if (kinds[extension] == kind) break;
      }
    }
    expect(kinds, {
      '.vi': LwDocKind.vi,
      '.vim': LwDocKind.vi,
      '.ctl': LwDocKind.control,
      '.llb': LwDocKind.llb,
      '.mnu': LwDocKind.menu,
      '.png': LwDocKind.vi,
    });
  });

  test('a block diagram reads as a tree of nodes, their terminals and the wires between them', () {
    var nodes = 0, terminals = 0, wires = 0, segments = 0, painted = 0;
    for (final path in sample(200)) {
      final file = parsed(path);
      if (file == null) continue;
      for (final o in diagram(file.doc)) {
        if (o.node case final node?) {
          nodes++;
          for (final (i, t) in node.terminals.indexed) {
            terminals++;
            expect(t.terminalHolder?.node, o, reason: path);
            expect(t.terminalHolder?.index, i, reason: path);
          }
        }
        if (o.wire case final wire?) {
          wires++;
          segments += wire.segments.length;
          for (final end in wire.ends) {
            expect(wire.terminals, contains(end.terminal), reason: path);
            expect(end.segment, lessThan(wire.segments.length), reason: path);
          }
          if (wire.source case final source?) expect(source.terminalHolder?.wire, o, reason: path);
        }
      }
      for (final p in file.doc.vi?.blockDiagram?.paint ?? const <LwPaint>[]) {
        painted++;
        expect(p.object.oid, isNonZero);
      }
      file.release();
    }
    expect([nodes, terminals, wires, segments, painted], everyElement(isPositive));
  });

  test('types, links, icons and fonts read through their views', () {
    var clusters = 0, links = 0, icons = 0, fonts = 0;
    for (final path in sample(200)) {
      final file = parsed(path);
      if (file == null) continue;
      final doc = file.doc;
      final vi = doc.vi;
      if (vi == null) continue;
      for (final t in vi.types.list) {
        if (t.cluster case final c?) {
          clusters++;
          expect(c.members.map((m) => m.code.name), everyElement(isNotNull), reason: path);
        }
        expect(
          t.numeric != null,
          t.code.name != null && lwCatalog.typeCodes.any((r) => r.code == t.code && r.shape == LwTypeShape.numeric),
        );
      }
      for (final list in [vi.links.vi, vi.links.diagram, vi.links.panel]) {
        for (final link in list ?? const <LwLink>[]) {
          links++;
          expect(link.name.join(':'), isA<String>());
        }
      }
      for (final icon in doc.icons) {
        icons++;
        expect(icon.pixels.length, 32 * 32);
      }
      fonts += vi.fonts?.items.length ?? 0;
      file.release();
    }
    expect([clusters, links, icons, fonts], everyElement(isPositive));
  });

  test('texts outside ASCII read as strings', () {
    final found = <String>[];
    for (final path in corpusViFiles().where((f) => f.contains('NEVSTOP')).take(200)) {
      final file = parsed(path);
      if (file == null) continue;
      for (final o in diagram(file.doc)) {
        final text = o.label?.part.textRecField.text ?? '';
        if (text.runes.any((r) => r > 0x7f)) found.add(text);
      }
      file.release();
      if (found.length > 10) break;
    }
    expect(found, isNotEmpty);
    expect(found.join(), isNot(contains('\ufffd')));
  });

  test('an LLB holds its files as documents of their own', () {
    final path = corpusViFiles().firstWhere((f) => f.toLowerCase().endsWith('.llb'));
    final file = parsed(path)!;
    final members = file.doc.llb!.members.where((m) => m.kind == LwLlbMemberKind.doc);
    expect(members, isNotEmpty);
    for (final m in members) {
      expect(m.name, isNotEmpty);
      expect(m.doc!.kind, anyOf(LwDocKind.vi, LwDocKind.control));
      expect(m.doc!.vi!.name, m.name);
    }
    file.release();
  });

  test("a constant's compound value reads as the values of its members and elements", () {
    var clusters = 0, arrays = 0;
    for (final path in corpusViFiles().where((f) => f.endsWith('.vi'))) {
      if (clusters > 0 && arrays > 0) break;
      final file = parsed(path);
      if (file == null) continue;
      for (final o in diagram(file.doc)) {
        final value = o.constant?.constValue;
        if (value?.cluster case final members?) {
          clusters++;
          expect(members.map((m) => m.kind), everyElement(isA<LwDataKind>()));
        }
        if (value?.array case final a?) {
          arrays++;
          final count = a.dimensions.fold(1, (n, d) => n * d);
          expect(a.elements.isEmpty ? a.numbers.length >= count : a.elements.length == count, isTrue, reason: path);
        }
      }
      file.release();
    }
    expect([clusters, arrays], everyElement(isPositive));
  });

  test('emit writes a file that parses to the same document', () {
    for (final path in sample(100)) {
      final file = parsed(path);
      if (file == null) continue;
      final again = LwDocument.parse(file.emit(LwDocForm.stored));
      expect(again.emit(LwDocForm.inflated), file.emit(LwDocForm.inflated), reason: path);
      again.release();
      file.release();
    }
  });

  test('every member of every struct a document reaches reads', () {
    var read = 0;
    for (final path in sample(300)) {
      final file = parsed(path);
      if (file == null) continue;
      final seen = <LwRef>{};
      void visit(Object? v) {
        read++;
        switch (v) {
          case LwRef() when seen.add(v):
            for (final (_, member) in v.memberValues) {
              visit(member);
            }
          case TypedData():
            break;
          case List<Object?>():
            v.forEach(visit);
        }
      }

      visit(LwRef('Doc', file.doc));
      file.release();
    }
    expect(read, greaterThan(1000000));
  });
}
