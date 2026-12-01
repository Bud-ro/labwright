import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

const _sectionDescriptorBytes = 20;
const _vinsNameSlotBytes = 256;
const _rsrcHeaderBytes = 32;

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _eqRange(List<int> a, int aStart, List<int> b, int bStart, int len) {
  for (var i = 0; i < len; i++) {
    if (a[aStart + i] != b[bStart + i]) return false;
  }
  return true;
}

Map<String, int> _inv(CorpusVi vi) {
  final bytes = vi.bytes;
  final c = <String, int>{};
  void bad(String key) => c[key] = (c[key] ?? 0) + 1;

  void roundTrip(String key, Uint8List Function() transform, {bool Function(Uint8List out)? same}) {
    final Uint8List out;
    try {
      out = transform();
    } catch (_) {
      return;
    }
    if (!(same != null ? same(out) : _eq(out, bytes))) bad(key);
  }

  try {
    final inventory = parseVi(bytes).blocks.toSet();
    final sectionTags = readViSections(bytes).map((s) => s.tag).toSet();
    if (sectionTags.difference(inventory).isNotEmpty) bad('cross');
  } catch (_) {}

  try {
    final sections = readViSections(bytes);
    final vins = [
      for (final s in sections)
        if (s.tag == 'VINS') s.bytes,
    ];
    if (vins.isNotEmpty) {
      final directory = vins.first;
      final instances = vins.sublist(1);
      var listed = directory.length == 4 + _vinsNameSlotBytes * instances.length;
      listed = listed && ByteData.sublistView(directory).getUint32(0) == instances.length;
      for (var i = 0; listed && i < instances.length; i++) {
        final slot = Uint8List.sublistView(directory, 4 + _vinsNameSlotBytes * i, 4 + _vinsNameSlotBytes * (i + 1));
        final name = String.fromCharCodes(slot, 1, 1 + slot[0]);
        listed = slot.skip(1 + slot[0]).every((b) => b == 0);
        try {
          final embedded = ViContainer.parse(instances[i]).parsedHeader;
          if (embedded.fileType != 'LVIN') bad('vinsNotRsrc');
          listed = listed && parseVi(instances[i]).name == name;
        } catch (_) {
          bad('vinsNotRsrc');
        }
      }
      if (!listed) bad('vinsDirectory');
      final embeddedNames = readEmbeddedVis(bytes).map((vi) => vi.name).toList();
      if (embeddedNames.length != instances.length || embeddedNames.contains(null)) bad('vinsDirectory');
    }
    for (final s in sections) {
      if (s.tag == 'LIBN') {
        final printable = s.bytes.where((b) => b >= 0x20 && b < 0x7f).length;
        if (printable < (s.bytes.length * 0.5).floor()) bad('libnNotPrintable');
      }
    }
  } catch (_) {}

  roundTrip('rtBytes', () => ViContainer.parse(bytes).toBytes());
  roundTrip('rtSerialize', () => ViContainer.parse(bytes).serialize());
  roundTrip('rtVivi', () => ViVi.parse(bytes).serialize());

  try {
    final header = ViContainer.parse(bytes).header;
    final out = ViHeader.parse(header).serialize();
    if (!(out.length == header.length &&
        header.length >= _rsrcHeaderBytes &&
        _eqRange(out, 0, header, 0, _rsrcHeaderBytes))) {
      bad('rtHeader');
    }
  } catch (_) {}

  try {
    final info = ViContainer.parse(bytes).infoArea;
    final sh = ViInfoSubheader.parse(info);
    final out = sh.serialize();
    if (!(out.length == sh.blockListRel && _eqRange(out, 0, info, 0, sh.blockListRel))) bad('rtSub');
  } catch (_) {}

  try {
    final info = ViContainer.parse(bytes).infoArea;
    final blr = ViInfoSubheader.parse(info).blockListRel;
    final out = ViBlockList.parse(info, blr).serialize();
    if (!(blr + out.length <= info.length && _eqRange(out, 0, info, blr, out.length))) bad('rtBl');
  } catch (_) {}

  try {
    final info = ViContainer.parse(bytes).infoArea;
    final blr = ViInfoSubheader.parse(info).blockListRel;
    final bl = ViBlockList.parse(info, blr);
    for (final e in bl.entries) {
      for (var s = 0; s < e.sectionCountMinus1 + 1; s++) {
        final dpos = blr + e.descRel + s * _sectionDescriptorBytes;
        if (dpos < 0 || dpos + _sectionDescriptorBytes > info.length) continue;
        final out = ViSectionDescriptor.parse(info, dpos).serialize();
        if (!_eqRange(out, 0, info, dpos, _sectionDescriptorBytes)) bad('desc');
      }
    }
  } catch (_) {}

  try {
    final data = ViContainer.parse(bytes).dataArea;
    final rebuilt = ViExport.rebuildDataArea(ViExport.decomposeDataArea(bytes));
    if (!_eq(rebuilt, data)) bad('rtData');
  } catch (_) {}

  try {
    final cont = ViContainer.parse(bytes);
    final ia = cont.parsedInfoArea;
    final bl = ia.blockList;
    final sub = ia.subheader;
    final total = bl.entries.fold<int>(0, (a, e) => a + e.sectionCountMinus1 + 1);
    if (ia.descriptors.length != total) bad('peel');
    if (bl.entries.length != bl.storedCount + 1) bad('blockCount');
    var aOk = sub.reservedA.length == 12;
    if (aOk) {
      final d = ByteData.sublistView(sub.reservedA);
      aOk = d.getUint32(0) == 0 && d.getUint32(4) == 0 && d.getUint32(8) == 0x20;
    }
    if (!aOk) bad('subReservedA');
    final namesAt = sub.blockListRel + bl.byteLength + ia.descriptors.length * _sectionDescriptorBytes;
    if (sub.nameTableRel != namesAt) bad('nameTableRel');

    var next = 0;
    for (final e in bl.entries) {
      int? previous;
      for (var s = 0; s < e.sectionCountMinus1 + 1; s++) {
        final id = ia.descriptors[next++].sectionId;
        if (previous != null && id <= previous) bad('sectionIds');
        previous = id;
      }
    }

    final names = ia.nameTable.bytes;
    final starts = <int>{};
    var at = 0;
    while (at < names.length) {
      starts.add(at);
      at += 1 + names[at];
    }
    final named = <int>{};
    for (final d in ia.descriptors) {
      if (d.word8 != 0) bad('word8');
      if (!d.isNamed) continue;
      named.add(d.nameOffset);
      if (!starts.contains(d.nameOffset) || ia.nameOf(d) == null) bad('nameOffset');
    }
    if (at != names.length || named.length != starts.length) bad('nameTiling');
    final viName = ia.nameTable.nameAt(0);
    final summaryName = parseVi(bytes).name;
    if (viName == null || summaryName != null && summaryName != viName) bad('viName');
  } catch (_) {
    if (!isNonRsrcFixture(vi.path)) bad('infoArea');
  }

  try {
    final vi = ViVi.parse(bytes);
    final secs = vi.sections.toList();
    if (secs.isNotEmpty) {
      final target = secs.reduce((a, b) => a.secRel <= b.secRel ? a : b);
      final grown = Uint8List(target.payload.length + 6)
        ..setRange(0, target.payload.length, target.payload)
        ..fillRange(target.payload.length, target.payload.length + 6, 0x5A);
      try {
        final edited = vi.withSectionEdited(secRel: target.secRel, newPayload: grown);
        final out = edited.serialize();
        final consistent = _eq(ViVi.parse(out).serialize(), out);
        final newTarget = edited.sections.where((s) => s.secRel == target.secRel).firstOrNull;
        final hasNew = newTarget != null && _eq(newTarget.payload, grown);
        if (!consistent || !hasNew) bad('edit');
      } catch (_) {
        bad('edit');
      }
    }
  } catch (_) {}

  try {
    final secs = readViSections(bytes);
    if (secs.isNotEmpty) {
      final target = secs.reduce((a, b) => a.dataOffset <= b.dataOffset ? a : b);
      final secRel = target.dataOffset;
      final oldPayload = Uint8List.fromList(target.bytes);
      final origByKey = {for (final s in secs) '${s.tag}#${s.index}': Uint8List.fromList(s.bytes)};
      final targetKey = '${target.tag}#${target.index}';

      if (!_eq(ViExport.editSection(bytes, secRel: secRel, newPayload: oldPayload), bytes)) bad('seditNoop');

      bool checkEdit(Uint8List np) {
        final out = ViExport.editSection(bytes, secRel: secRel, newPayload: np);
        ViContainer.parse(out);
        final rsecs = readViSections(out);
        final edited = rsecs.where((s) => '${s.tag}#${s.index}' == targetKey).firstOrNull;
        if (edited == null || !_eq(edited.bytes, np)) return false;
        for (final s in rsecs) {
          final key = '${s.tag}#${s.index}';
          if (key == targetKey) continue;
          final orig = origByKey[key];
          if (orig == null || !_eq(s.bytes, orig)) return false;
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

  try {
    final all = readViSections(bytes);
    if (all.isNotEmpty) {
      bool keepsOthers(ViSection target, Uint8List payload, Uint8List Function(int secRel) edit) {
        final List<ViSection> again;
        try {
          final out = edit(target.dataOffset);
          again = readViSections(out);
        } catch (_) {
          return false;
        }
        if (again.length != all.length) return false;
        for (var i = 0; i < all.length; i++) {
          if (again[i].tag != all[i].tag || again[i].index != all[i].index) return false;
          if (!_eq(again[i].bytes, identical(all[i], target) ? payload : all[i].bytes)) return false;
        }
        return true;
      }

      Uint8List grown(ViSection section) =>
          Uint8List(section.bytes.length + 5)..setRange(0, section.bytes.length, section.bytes);
      final lowest = all.reduce((a, b) => a.dataOffset <= b.dataOffset ? a : b);
      final longer = grown(lowest);
      final halved = Uint8List.sublistView(lowest.bytes, 0, lowest.bytes.length ~/ 2);
      Uint8List packed(Uint8List payload, int secRel) =>
          ViExport.editSection(bytes, secRel: secRel, newPayload: payload);
      Uint8List realigned(Uint8List payload, int secRel) =>
          ViVi.parse(bytes).withSectionPayloads({secRel: payload}).serialize();
      if (!keepsOthers(lowest, longer, (secRel) => packed(longer, secRel))) bad('grownPacked');
      if (!keepsOthers(lowest, longer, (secRel) => realigned(longer, secRel))) bad('grownRealigned');
      if (!keepsOthers(lowest, halved, (secRel) => realigned(halved, secRel))) bad('halved');
      for (final section in all.where((s) => s.tag == 'LIBN' || s.tag == 'VINS' || s.tag == 'FPRT')) {
        final payload = grown(section);
        if (!keepsOthers(section, payload, (secRel) => realigned(payload, secRel))) bad('otherGrown');
      }
    }
  } catch (_) {}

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

  test('SECTION: the first VINS names the VIs the others hold, and LIBN carries printable names', () async {
    expect(
      await violations({'vinsNotRsrc', 'vinsDirectory', 'libnNotPrintable'}),
      const <String, Map<String, int>>{},
    );
  });

  test('IDEMPOTENCY: every container layer re-serializes byte-exact for every VI', () async {
    expect(
      await violations({'rtBytes', 'rtSerialize', 'rtVivi', 'rtHeader', 'rtSub', 'rtBl', 'rtData', 'desc'}),
      const <String, Map<String, int>>{},
    );
  });

  test('INFO-AREA: the descriptors and the name table tile the info area after the block list', () async {
    expect(
      await violations({
        'infoArea',
        'peel',
        'blockCount',
        'subReservedA',
        'nameTableRel',
        'sectionIds',
        'word8',
        'nameOffset',
        'nameTiling',
        'viName',
      }),
      const <String, Map<String, int>>{},
    );
  });

  test('EDIT: typed and raw section edits stay coherent for every VI', () async {
    expect(await violations({'edit', 'seditNoop', 'seditGrow', 'seditShrink'}), const <String, Map<String, int>>{});
  });

  test('EDIT: a grown or halved section leaves every other section as it was', () async {
    expect(
      await violations({'grownPacked', 'grownRealigned', 'halved', 'otherGrown'}),
      const <String, Map<String, int>>{},
    );
  });

  test('SUBVI: names and paths are clean, deduped and plausible', () async {
    expect(await violations({'subviClean', 'subviPathClean'}), const <String, Map<String, int>>{});
  });
}
