import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

const _magic = [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a];

Uint8List _container(List<int> data, List<int> info) {
  final header = Uint8List(32)..setRange(0, 6, _magic);
  ByteData.sublistView(header)
    ..setUint32(16, 32 + data.length)
    ..setUint32(24, 32)
    ..setUint32(28, data.length);
  return u8([...header, ...data, ...info]);
}

void _stampHeader(Uint8List b, [int at = 0]) {
  b.setRange(at, at + 6, _magic);
  ByteData.sublistView(b, at).setUint16(6, 3);
  b.setRange(at + 8, at + 12, 'LVIN'.codeUnits);
  b.setRange(at + 12, at + 16, 'LBVW'.codeUnits);
}

Uint8List _minimalVi() {
  final bytes = _container([1, 2, 3, 4], [for (var i = 0; i < 0x34; i++) 0, 0, 0, 0, 0, 7, 7]);
  bytes.setRange(36, 42, _magic);
  ByteData.sublistView(bytes, 36).setUint32(0x2c, 0x34);
  return bytes;
}

void main() {
  group('ViContainer', () {
    test('parse -> toBytes is byte-exact; the three regions partition the file', () {
      final bytes = _container([1, 2, 3, 4, 5], [9, 8, 7]);
      final c = ViContainer.parse(bytes);
      expect(c.header.length, 32);
      expect(c.dataArea, orderedEquals([1, 2, 3, 4, 5]));
      expect(c.infoArea, orderedEquals([9, 8, 7]));
      expect(c.toBytes(), orderedEquals(bytes));
      expect(c.header.length + c.dataArea.length + c.infoArea.length, bytes.length, reason: 'no gap/overlap');
    });

    test('rejects a non-RSRC / mis-ordered container', () {
      expect(() => ViContainer.parse(Uint8List(10)), throwsA(isA<ViFormatException>()));
      final bad = _container([1, 2, 3, 4], const []);
      ByteData.sublistView(bad).setUint32(16, 8);
      expect(
        () => ViContainer.parse(bad),
        throwsA(isA<ViFormatException>()),
        reason: 'infoOffset < dataOffset is mis-ordered: rejected, never silently mangled',
      );
    });
  });

  group('ViHeader', () {
    test('parse -> serialize round-trips every field byte-exact', () {
      final bytes = _container([1, 2, 3, 4, 5], [9, 8, 7]);
      final h = ViHeader.parse(bytes);
      expect((h.formatVersion, h.dataOffset, h.infoOffset, h.dataSize), (0, 32, 37, 5));
      expect(h.serialize(), orderedEquals(bytes.sublist(0, 32)));

      final real = Uint8List(32);
      _stampHeader(real);
      ByteData.sublistView(real)
        ..setUint32(16, 19968)
        ..setUint32(20, 2097)
        ..setUint32(24, 32)
        ..setUint32(28, 19936);
      final p = ViHeader.parse(real);
      expect((p.formatVersion, p.fileType, p.creator), (3, 'LVIN', 'LBVW'));
      expect((p.infoOffset, p.infoSize, p.dataOffset, p.dataSize), (19968, 2097, 32, 19936));
      expect(p.serialize(), orderedEquals(real));
    });

    test('rejects a non-RSRC / too-short header', () {
      expect(() => ViHeader.parse(Uint8List(10)), throwsA(isA<ViFormatException>()));
      expect(() => ViHeader.parse(Uint8List(32)), throwsA(isA<ViFormatException>()));
    });
  });

  group('ViInfoSubheader', () {
    test('parses the dup header + blockListRel + reserved fields, serializes byte-exact', () {
      final info = Uint8List(0x40);
      _stampHeader(info);
      ByteData.sublistView(info)
        ..setUint32(0x28, 0x20)
        ..setUint32(0x2c, 0x34)
        ..setUint32(0x30, 0x0810);
      final sh = ViInfoSubheader.parse(info);
      expect((sh.blockListRel, sh.headerCopy.fileType), (0x34, 'LVIN'));
      expect(sh.reservedA, hasLength(0x2c - 32));
      expect(sh.reservedB, hasLength(0x34 - 0x30));
      expect((sh.reservedAMarker, sh.nameTableRel), (0x20, 0x0810));
      expect(sh.serialize(), orderedEquals(info.sublist(0, 0x34)));
    });

    test('rejects an implausible blockListRel', () {
      final info = Uint8List(0x40);
      ByteData.sublistView(info).setUint32(0x2c, 0x99999);
      expect(() => ViInfoSubheader.parse(info), throwsA(isA<ViFormatException>()));
    });
  });

  group('ViBlockList', () {
    test('parses the stored count and one entry more, and serializes byte-exact', () {
      final region = u8([
        0, 0, 0, 1, //
        ...'LVSR'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0x1c,
        ...'BDHb'.codeUnits, 0, 0, 0, 1, 0, 0, 0, 0x30,
      ]);
      final info = Uint8List(0x34 + region.length)..setRange(0x34, 0x34 + region.length, region);
      final bl = ViBlockList.parse(info, 0x34);
      expect((bl.storedCount, bl.entries.length), (1, 2));
      expect((bl.entries[0].tag, bl.entries[0].descRel), ('LVSR', 0x1c));
      expect((bl.entries[1].tag, bl.entries[1].sectionCountMinus1), ('BDHb', 1));
      expect(bl.byteLength, region.length);
      expect(bl.serialize(), orderedEquals(region));
    });

    test('leaves out a last entry that is cut short or has a non-printable tag', () {
      Uint8List infoWith(List<int> trailing) {
        final region = u8([
          0, 0, 0, 1, //
          ...'LVSR'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0x10,
          ...trailing,
        ]);
        return Uint8List(0x34 + region.length)..setRange(0x34, 0x34 + region.length, region);
      }

      final unprintable = ViBlockList.parse(infoWith(List.filled(12, 0)), 0x34);
      expect((unprintable.entries.single.tag, unprintable.byteLength), ('LVSR', 4 + 12));
      expect(unprintable.serialize().sublist(0, 4), orderedEquals([0, 0, 0, 1]), reason: 'the stored count is kept');
      expect(ViBlockList.parse(infoWith(const []), 0x34).entries, hasLength(1), reason: 'out of range');
    });

    test('rejects an implausible count', () {
      final info = Uint8List(0x40);
      ByteData.sublistView(info).setUint32(0x34, 999999);
      expect(() => ViBlockList.parse(info, 0x34), throwsA(isA<ViFormatException>()));
    });
  });

  group('ViSectionDescriptor', () {
    test('parses the section id, name offset and secRel, and serializes byte-exact', () {
      final rec = Uint8List(4 + ViSectionDescriptor.byteSize);
      ByteData.sublistView(rec)
        ..setInt32(4, 7)
        ..setUint32(8, 0x0a)
        ..setUint32(12, 0)
        ..setUint32(16, 0x4d40)
        ..setUint32(20, 0x84326404);
      final sd = ViSectionDescriptor.parse(rec, 4);
      expect(
        (sd.sectionId, sd.nameOffset, sd.word8, sd.secRel, sd.word16, sd.isNamed),
        (7, 0x0a, 0, 0x4d40, 0x84326404, true),
      );
      expect(sd.serialize(), orderedEquals(rec.sublist(4)));
      expect(sd.withSecRel(0x5000).serialize().sublist(12, 16), [0, 0, 0x50, 0]);
      ByteData.sublistView(rec).setUint32(8, ViSectionDescriptor.unnamed);
      expect(ViSectionDescriptor.parse(rec, 4).isNamed, isFalse);
      expect(() => ViSectionDescriptor.parse(rec, 5), throwsA(isA<ViFormatException>()));
    });
  });

  group('ViNameTable', () {
    test('reads the Pascal name at an offset, and none where none fits', () {
      final table = ViNameTable(u8([...pascal('Facade.vi'), ...pascal('FP Rect')]));
      expect(
        (table.nameAt(0), table.nameAt(10), table.nameAt(17), table.nameAt(11)),
        ('Facade.vi', 'FP Rect', null, null),
      );
      expect(table.serialize(), viewOf(table.bytes));
    });
  });

  group('ViInfoArea + ViVi + ViExport', () {
    test('ViInfoArea keeps the bytes after a block list without clean descriptors as they are', () {
      final info = Uint8List(0x34 + 4 + 12 + 5);
      _stampHeader(info);
      ByteData.sublistView(info).setUint32(0x2c, 0x34);
      info.setRange(0x38, 0x3c, 'BDHb'.codeUnits);
      info.setRange(0x34 + 4 + 12, info.length, const [0xDE, 0xAD, 0xBE, 0xEF, 0x01]);
      final ia = ViInfoArea.parse(info);
      expect((ia.blockList.entries.single.tag, ia.descriptors.length), ('BDHb', 0));
      expect(ia.rest, orderedEquals([0xDE, 0xAD, 0xBE, 0xEF, 0x01]));
      expect(ia.serialize(), orderedEquals(info));
    });

    test('ViInfoArea reads every descriptor and the names they point at', () {
      final file = buildRsrc([
        (
          tag: 'LVSR',
          sections: [
            [1],
          ],
        ),
        (
          tag: 'TRec',
          sections: [
            [2],
            [3],
          ],
        ),
      ], name: 'A.vi');
      final container = ViContainer.parse(file);
      final info = container.parsedInfoArea;
      expect(info.descriptors.map((d) => (d.sectionId, d.secRel, info.nameOf(d))), [
        (0, 0, 'A.vi'),
        (0, 8, null),
        (1, 16, null),
      ]);
      expect((info.subheader.nameTableRel, ViVi.parse(file).name), (container.infoArea.length - 5, 'A.vi'));
      expect(info.serialize(), orderedEquals(container.infoArea));
    });

    test('ViContainer.serialize and ViVi.parse->serialize reproduce the original bytes', () {
      final bytes = _minimalVi();
      final c = ViContainer.parse(bytes);
      expect(c.serialize(), orderedEquals(c.toBytes()));
      expect(c.serialize(), orderedEquals(bytes));
      final vi = ViVi.parse(bytes);
      expect(vi.serialize(), orderedEquals(bytes));
      expect(vi.header.dataOffset, 32);
      expect(vi.infoArea.blockList.entries, isEmpty);
    });

    test('withSectionEdited / editSection reject a secRel that is not a section start', () {
      expect(
        () => ViVi.parse(_minimalVi()).withSectionEdited(secRel: 0, newPayload: u8([9])),
        throwsA(isA<ViFormatException>()),
      );
      expect(
        () => ViExport.editSection(_container([1, 2, 3, 4], const []), secRel: 0, newPayload: u8([9])),
        throwsA(isA<ViFormatException>()),
      );
    });

    test('withRemappedSecRels rebinds every descriptor, and refuses an unaccounted move', () {
      final file = buildRsrc([
        (
          tag: 'LVSR',
          sections: [
            [1],
          ],
        ),
        (
          tag: 'FTAB',
          sections: [
            [2],
          ],
        ),
      ]);
      final area = ViContainer.parse(file).parsedInfoArea;
      expect(area.descriptors.map((d) => d.secRel), [0, 8]);
      final moved = area.withRemappedSecRels({0: 0x140, 8: 0x240});
      expect(moved.descriptors.map((d) => d.secRel), [0x140, 0x240]);
      expect(area.withRemappedSecRels({8: 8}).serialize(), orderedEquals(area.serialize()));
      expect(
        () => area.withRemappedSecRels({0x300: 0x340}),
        throwsA(isA<ViFormatException>()),
        reason: 'a section moved that no descriptor accounts for must refuse, not silently desync',
      );
    });

    test('an edit that moves data keeps every section after it, wherever the named one sits', () {
      final rsrc = buildRsrc([
        (
          tag: 'vers',
          sections: [
            [1, 2, 3],
          ],
        ),
        (tag: 'LIBN', sections: ['My.lvlib'.codeUnits]),
        (
          tag: 'LVSR',
          sections: [
            [7, 7],
          ],
        ),
        (tag: 'FPRT', sections: ['rect'.codeUnits]),
      ]);
      List<List<int>> payloads(Uint8List file) => [for (final section in readViSections(file)) section.bytes];
      final [vers, libn, _, _] = readViSections(rsrc);
      final grown = u8([1, 2, 3, 4, 5, 6, 7, 8]);
      final expected = [
        grown,
        'My.lvlib'.codeUnits,
        [7, 7],
        'rect'.codeUnits,
      ];
      expect(payloads(ViExport.editSection(rsrc, secRel: vers.dataOffset, newPayload: grown)), expected);
      expect(payloads(ViVi.parse(rsrc).withSectionPayloads({vers.dataOffset: grown}).serialize()), expected);
      final renamed = ViVi.parse(rsrc).withSectionPayloads({libn.dataOffset: u8('Other.lvlib'.codeUnits)}).serialize();
      expect(payloads(renamed)[1], 'Other.lvlib'.codeUnits);
      expect(ViVi.parse(renamed).name, 'fixture.vi');
    });

    test('rebuildDataArea serializes sections as [u32 len][payload] and gaps verbatim', () {
      final out = ViExport.rebuildDataArea([
        ViSectionData(secRel: 0, payload: u8([1, 2, 3])),
        ViGap(u8([0, 0])),
        ViSectionData(secRel: 9, payload: u8([9])),
      ]);
      expect(out, orderedEquals([0, 0, 0, 3, 1, 2, 3, 0, 0, 0, 0, 0, 1, 9]));
      final edited = ViExport.rebuildDataArea([
        ViSectionData(secRel: 0, payload: u8([7, 7, 7, 7, 7])),
      ]);
      expect(edited, orderedEquals([0, 0, 0, 5, 7, 7, 7, 7, 7]), reason: 'length prefix recomputed');
    });
  });
}
