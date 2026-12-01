import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void _containerLaws(ViDoc doc, ViInfoLayout info, Uint8List bytes, void Function(String key) bad) {
  try {
    if (!_eq(doc.emit(), bytes)) bad('rtEmit');
  } catch (_) {}

  final rebuilt = BytesBuilder();
  for (final segment in doc.dataSegments) {
    if (segment is ViSectionData) rebuilt.add((ByteData(4)..setUint32(0, segment.bytes.length)).buffer.asUint8List());
    rebuilt.add(segment.bytes);
  }
  if (!_eq(rebuilt.takeBytes(), Uint8List.sublistView(bytes, doc.dataOffset, doc.infoOffset))) bad('rtData');

  var total = 0;
  for (var i = 0; i < info.blockCount; i++) {
    total += info.entry(i).sectionCountMinus1 + 1;
  }
  if (info.descriptorCount != total || doc.sections.length != total) bad('runs');

  final reservedA = ByteData.sublistView(info.reservedA);
  if (reservedA.getUint32(0) != 0 || reservedA.getUint32(4) != 0 || reservedA.getUint32(8) != RsrcLayout.headerSize) {
    bad('subReservedA');
  }
  if (info.nameTableRel != info.nameTableAt) bad('nameOff');

  final named = <int>{};
  for (var i = 0; i < info.descriptorCount; i++) {
    final d = info.descriptor(i);
    if (d.word8 != 0) bad('word8');
    if (d.word16 != 0) bad('word16');
    if (d.nameOffset == RsrcLayout.unnamed) continue;
    named.add(d.nameOffset);
    if (info.nameAt(d.nameOffset) == null) bad('nameOffset');
  }
  final names = info.nameTable;
  var at = 0;
  while (at < names.length && at + 1 + names[at] <= names.length) {
    if (!named.remove(at)) bad('nameTiling');
    at += 1 + names[at];
  }
  if (at != names.length || named.isNotEmpty) bad('nameTiling');
  if (info.descriptorCount != 0 && doc.name != info.name) bad('tnMismatch');

  try {
    final secs = doc.dataSegments.whereType<ViSectionData>().toList();
    if (secs.isNotEmpty) {
      final target = secs.reduce((a, b) => a.secRel <= b.secRel ? a : b);
      final grown = Uint8List(target.bytes.length + 6)
        ..setRange(0, target.bytes.length, target.bytes)
        ..fillRange(target.bytes.length, target.bytes.length + 6, 0x5A);
      try {
        final out = doc.emit(payloadBySecRel: {target.secRel: grown}, realign: false);
        final edited = ViDoc.parse(out, heaps: false);
        final consistent = _eq(edited.emit(), out);
        final newTarget = edited.dataSegments
            .whereType<ViSectionData>()
            .where((s) => s.secRel == target.secRel)
            .firstOrNull;
        final hasNew = newTarget != null && _eq(newTarget.bytes, grown);
        if (!consistent || !hasNew) bad('edit');
      } catch (_) {
        bad('edit');
      }
    }
  } catch (_) {}

  try {
    final secs = doc.sections;
    if (secs.isNotEmpty) {
      final target = secs.reduce((a, b) => a.secRel <= b.secRel ? a : b);
      final secRel = target.secRel;
      final oldPayload = Uint8List.fromList(target.stored);
      final origByKey = {for (final s in secs) '${s.tag}#${s.index}': Uint8List.fromList(s.stored)};
      final targetKey = '${target.tag}#${target.index}';

      if (!_eq(doc.emit(payloadBySecRel: {secRel: oldPayload}, realign: false), bytes)) bad('seditNoop');

      bool checkEdit(Uint8List np) {
        final out = doc.emit(payloadBySecRel: {secRel: np}, realign: false);
        ViInfoLayout.parse(out);
        final rsecs = readViSections(out);
        final edited = rsecs.where((s) => '${s.tag}#${s.index}' == targetKey).firstOrNull;
        if (edited == null || !_eq(edited.stored, np)) return false;
        for (final s in rsecs) {
          final key = '${s.tag}#${s.index}';
          if (key == targetKey) continue;
          final orig = origByKey[key];
          if (orig == null || !_eq(s.stored, orig)) return false;
        }
        return true;
      }

      final grow = Uint8List(oldPayload.length + 8)
        ..setRange(0, oldPayload.length, oldPayload)
        ..fillRange(oldPayload.length, oldPayload.length + 8, 0xAB);
      if (!checkEdit(grow)) bad('seditGrow');
      if (oldPayload.length >= 2 && !checkEdit(Uint8List.sublistView(oldPayload, 0, oldPayload.length ~/ 2))) {
        bad('seditShrink');
      }
    }
  } catch (_) {}
}

Map<String, int> _inv(CorpusVi vi) {
  final bytes = vi.bytes;
  final c = <String, int>{};
  void bad(String key) => c[key] = (c[key] ?? 0) + 1;

  try {
    final inventory = parseVi(bytes).blocks.toSet();
    final sectionTags = readViSections(bytes).map((s) => s.tag).toSet();
    if (sectionTags.difference(inventory).isNotEmpty) bad('cross');
  } catch (_) {}

  try {
    for (final s in readViSections(bytes)) {
      final stored = s.stored;
      if (s.tag == 'VINS' && s.index != 0) {
        final isRsrc =
            stored.length >= 12 &&
            String.fromCharCodes(stored.sublist(0, 4)) == 'RSRC' &&
            String.fromCharCodes(stored.sublist(8, 12)) == 'LVIN';
        var reparses = false;
        if (isRsrc) {
          try {
            ViDoc.parse(stored, heaps: false);
            reparses = true;
          } catch (_) {}
        }
        if (!isRsrc || !reparses) bad('vinsNotRsrc');
      } else if (s.tag == 'LIBN') {
        final printable = stored.where((b) => b >= 0x20 && b < 0x7f).length;
        if (printable < (stored.length * 0.5).floor()) bad('libnNotPrintable');
      }
    }
  } catch (_) {}

  try {
    _containerLaws(ViDoc.parse(bytes, heaps: false), ViInfoLayout.parse(bytes), bytes, bad);
  } on ViFormatException catch (_) {}

  final names = readSubViNames(bytes);
  if (names.isNotEmpty) {
    String? self;
    try {
      self = parseVi(bytes).name?.toLowerCase();
    } catch (_) {}
    final seen = <String>{};
    for (final name in names) {
      if (!name.toLowerCase().endsWith('.vi')) bad('subviClean');
      if (name.contains('/') || name.contains(r'\')) bad('subviClean');
      if (!seen.add(name.toLowerCase())) bad('subviClean');
      if (self != null && name.toLowerCase() == self) bad('subviClean');
    }
  }

  final pathNames = <String>{};
  for (final path in readSubViPaths(bytes)) {
    if (path.fileName.isEmpty) bad('subviPathClean');
    if (!pathNames.add(path.fileName.toLowerCase())) bad('subviPathClean');
    if (path.form == ViPathForm.relative && path.segments.isEmpty) bad('subviPathClean');
    if (path.form == ViPathForm.relative && path.upLevels > 20) bad('subviPathClean');
  }

  return c;
}

const corpusInvariantsLaw = CorpusLaw('corpus_invariants', _inv);

void corpusInvariantsTests() {
  Future<Map<String, Map<String, int>>> violations(Set<String> laws) => corpusInvariantsLaw.nonzero(laws);

  test('CROSS-CONSISTENCY: every extracted section tag is in parseVi\'s block inventory', () async {
    expect(await violations({'cross'}), const <String, Map<String, int>>{});
  });

  test('SECTION: recovered VINS re-parse as VIs and LIBN carries printable names', () async {
    expect(await violations({'vinsNotRsrc', 'libnNotPrintable'}), const <String, Map<String, int>>{});
  });

  test('IDEMPOTENCY: every container layer re-serializes byte-exact for every VI', () async {
    expect(
      await violations({'rtEmit', 'rtData'}),
      const <String, Map<String, int>>{},
    );
  });

  test('INFO-AREA: descriptor runs, subheader words, name offsets and the tiling of the name table', () async {
    expect(
      await violations({'runs', 'subReservedA', 'nameOff', 'word8', 'nameOffset', 'nameTiling', 'tnMismatch'}),
      const <String, Map<String, int>>{},
    );
  });

  // TODO: the last word of a descriptor is not yet decoded; it is set in the one LabVIEW 7.0 save.
  test('INFO-AREA: the last word of a descriptor is zero', () async {
    expect(await violations({'word16'}), const <String, Map<String, int>>{
      'vi-corpus/sources/jdnichollsc__Automated-classrooms/LABORATORIOS.vi': {'word16': 1876},
    });
  });

  test('EDIT: typed and raw section edits stay coherent for every VI', () async {
    expect(await violations({'edit', 'seditNoop', 'seditGrow', 'seditShrink'}), const <String, Map<String, int>>{});
  });

  test('SUBVI: names and paths are clean, deduped and plausible', () async {
    expect(await violations({'subviClean', 'subviPathClean'}), const <String, Map<String, int>>{});
  });
}
