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

ViInfoLayout _layout(Uint8List info) => ViInfoLayout.parse(_container(const [], info));

Uint8List _fixture() => buildRsrc(
  [
    (
      tag: 'LVSR',
      sections: [
        [1, 2, 3, 4],
        [5, 6],
      ],
    ),
    (tag: 'LIBN', sections: ['My.lvlib'.codeUnits]),
    (
      tag: 'FTAB',
      sections: [
        [9, 9, 9],
      ],
    ),
  ],
  names: {('LIBN', 0): 'library'},
);

void main() {
  group('ViDoc container', () {
    test('parse -> emit is byte-exact; the header fields decode', () {
      final bytes = _fixture();
      final doc = ViDoc.parse(bytes);
      expect((doc.formatVersion, doc.fileType, doc.creator), (3, 'LVIN', 'LBVW'));
      final header = ByteData.sublistView(bytes);
      expect(
        (doc.infoOffset, doc.infoSize, doc.dataOffset, doc.dataSize),
        (header.getUint32(16), header.getUint32(20), 32, header.getUint32(28)),
      );
      expect(doc.infoOffset, doc.dataOffset + doc.dataSize, reason: 'no gap/overlap');
      expect((doc.name, doc.hasContainer), ('fixture.vi', true));
      expect(doc.emit(), orderedEquals(bytes));
      final short = ViDoc.parse(_minimalVi());
      expect(short.blocks, isEmpty);
      expect(
        short.emit,
        throwsA(isA<ViFormatException>().having((e) => e.message, 'message', 'block list entries out of range')),
      );
    });

    test('rejects a non-RSRC, too-short or mis-ordered container', () {
      expect(() => ViDoc.parse(Uint8List(10)), throwsA(isA<ViFormatException>()));
      expect(() => ViDoc.parse(Uint8List(64)), throwsA(isA<ViFormatException>()));
      expect(() => ViInfoLayout.parse(Uint8List(10)), throwsA(isA<ViFormatException>()));
      expect(() => ViInfoLayout.parse(Uint8List(32)), throwsA(isA<ViFormatException>()));
      final bad = _fixture();
      ByteData.sublistView(bad).setUint32(16, 8);
      expect(
        () => ViDoc.parse(bad).emit(),
        throwsA(isA<ViFormatException>()),
        reason: 'infoOffset < dataOffset is mis-ordered: rejected, never silently mangled',
      );
      expect(() => ViInfoLayout.parse(bad), throwsA(isA<ViFormatException>()));
    });

    test('the block table holds one entry more than the stored count', () {
      final doc = ViDoc.parse(_fixture());
      expect(doc.blocks, [
        (tag: 'LVSR', sectionCountMinus1: 1, descRel: 0x28),
        (tag: 'LIBN', sectionCountMinus1: 0, descRel: 0x28 + 40),
        (tag: 'FTAB', sectionCountMinus1: 0, descRel: 0x28 + 60),
      ]);
      expect(ByteData.sublistView(doc.file, doc.infoOffset).getUint32(0x34), 2, reason: 'stored count stays count-1');
    });

    test('every section is listed in block order with its id and name; the payloads are views', () {
      final doc = ViDoc.parse(_fixture());
      expect(doc.sections.map((s) => (s.tag, s.index, s.sectionId, s.name, s.word16)), [
        ('LVSR', 0, 0, 'fixture.vi', 0),
        ('LVSR', 1, 1, null, 0),
        ('LIBN', 0, 0, 'library', 0),
        ('FTAB', 0, 0, null, 0),
      ]);
      expect(String.fromCharCodes(doc.sections[2].stored), 'My.lvlib');
      expect(doc.sections.first.bytes, viewOf(Uint8List.sublistView(doc.file, 36, 40)));
      expect(doc.sections.map((s) => s.secRel), [0, 8, 16, 28]);
      expect(
        owningLibraryNamesOf(
          ViDoc.ofSections([
            sec('LIBN', [0, 0, 0, 1, 2, 0x61, 0x62]),
          ]).sections,
        ),
        ['ab'],
      );
    });

    test('the first VINS section names the instances the later ones hold', () {
      final instance = buildRsrc([
        (
          tag: 'LVSR',
          sections: [
            [1],
          ],
        ),
      ], name: 'own.vi');
      final directory = [
        0,
        0,
        0,
        2,
        ...pascal('one.vi'),
        ...List.filled(249, 0),
        ...pascal('two.vi'),
        ...List.filled(249, 0),
      ];
      final bytes = buildRsrc([
        (
          tag: 'VINS',
          sections: [directory, instance, instance],
        ),
      ]);
      expect(readEmbeddedVis(bytes).map((vi) => (vi.name, vi.sizeBytes)), [
        ('one.vi', instance.length),
        ('two.vi', instance.length),
      ]);
      final unlisted = buildRsrc([
        (
          tag: 'VINS',
          sections: [
            [0, 0, 0, 0],
            instance,
            [1, 2],
          ],
        ),
      ]);
      expect(readEmbeddedVis(unlisted).map((vi) => vi.name), ['own.vi', null]);
    });
  });

  group('ViInfoLayout', () {
    test('locates the header copy, blockListRel and reserved fields', () {
      final info = Uint8List(0x44);
      _stampHeader(info);
      ByteData.sublistView(info)
        ..setUint32(0x28, 0x20)
        ..setUint32(0x2c, 0x34)
        ..setUint32(0x30, 0x0810);
      final layout = _layout(info);
      expect((layout.blockListRel, String.fromCharCodes(layout.info, 8, 12)), (0x34, 'LVIN'));
      expect(layout.reservedA, hasLength(0x2c - 32));
      expect(layout.reservedB, hasLength(0x34 - 0x30));
      expect((ByteData.sublistView(layout.reservedA).getUint32(8), layout.nameTableRel), (0x20, 0x0810));
      expect(layout.info, orderedEquals(info));
    });

    test('rejects an implausible blockListRel or an info area without the header copy', () {
      final info = Uint8List(0x40);
      _stampHeader(info);
      ByteData.sublistView(info).setUint32(0x2c, 0x99999);
      expect(() => _layout(info), throwsA(isA<ViFormatException>()));
      final unstamped = Uint8List(0x40);
      ByteData.sublistView(unstamped).setUint32(0x2c, 0x34);
      expect(() => _layout(unstamped), throwsA(isA<ViFormatException>()));
    });

    test('reads the 12-byte entries of the block list, one more than the count', () {
      final region = u8([
        0, 0, 0, 1, //
        ...'LVSR'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0x10,
        ...'BDHb'.codeUnits, 0, 0, 0, 1, 0, 0, 0, 0x40,
      ]);
      Uint8List infoOf(int length) {
        final info = Uint8List(0x34 + length)..setRange(0x34, 0x34 + length, region.sublist(0, length));
        _stampHeader(info);
        ByteData.sublistView(info).setUint32(0x2c, 0x34);
        return info;
      }

      final layout = _layout(infoOf(region.length));
      expect(layout.blockCount, 2);
      expect((layout.entry(0).tag, layout.entry(0).descRel), ('LVSR', 0x10));
      expect((layout.entry(1).tag, layout.entry(1).sectionCountMinus1), ('BDHb', 1));
      expect((layout.blockListLength, layout.descriptorCount), (region.length, 0));
      expect(() => _layout(infoOf(region.length - 1)), throwsA(isA<ViFormatException>()));
    });

    test('rejects an implausible count', () {
      final info = Uint8List(0x40);
      _stampHeader(info);
      ByteData.sublistView(info)
        ..setUint32(0x2c, 0x34)
        ..setUint32(0x34, 999999);
      expect(() => _layout(info), throwsA(isA<ViFormatException>()));
      expect(() => ViDoc.parse(_container(const [], info)), throwsA(isA<ViFormatException>()));
    });

    test('reads the five words of each descriptor and the names; a poked word survives emit', () {
      final bytes = _fixture();
      final layout = ViInfoLayout.parse(bytes);
      expect((layout.descriptorCount, layout.nameTableRel), (4, layout.nameTableAt));
      expect([for (var i = 0; i < 4; i++) layout.descriptor(i).secRel], [0, 8, 16, 28]);
      expect(layout.descriptor(0), (sectionId: 0, nameOffset: 0, word8: 0, secRel: 0, word16: 0));
      expect(layout.descriptor(1), (sectionId: 1, nameOffset: 0xFFFFFFFF, word8: 0, secRel: 8, word16: 0));
      expect(layout.descriptor(2).nameOffset, 1 + 'fixture.vi'.length);
      expect((layout.name, layout.nameAt(layout.descriptor(2).nameOffset)), ('fixture.vi', 'library'));
      expect(layout.nameTable, [...pascal('fixture.vi'), ...pascal('library')]);
      expect((layout.nameAt(layout.nameTable.length), layout.nameAt(layout.nameTable.length - 1)), (null, null));
      final poked = _fixture();
      final at = ByteData.sublistView(poked).getUint32(16) + layout.descriptorsAt;
      ByteData.sublistView(poked)
        ..setUint32(at, 0xFABBCCDD)
        ..setUint32(at + 8, 0x1234)
        ..setUint32(at + 16, 0x55);
      expect(
        ViInfoLayout.parse(poked).descriptor(0),
        (sectionId: 0xFABBCCDD - 0x100000000, nameOffset: 0, word8: 0x1234, secRel: 0, word16: 0x55),
      );
      expect(ViDoc.parse(poked).emit(), orderedEquals(poked));
      expect(ViDoc.parse(poked).sections.first.word16, 0x55);
    });

    test('descriptors that do not run from the block list to the name table are not located', () {
      final bytes = _fixture();
      final infoOffset = ByteData.sublistView(bytes).getUint32(16);
      final nameTableAt = ViInfoLayout.parse(bytes).nameTableAt;
      for (final (at, value) in [(0x30, nameTableAt + 1), (0x34 + 4 + 12 + 8, 0x28 + 60), (0x34 + 4 + 24 + 4, 1)]) {
        final damaged = Uint8List.fromList(bytes);
        ByteData.sublistView(damaged).setUint32(infoOffset + at, value);
        final layout = ViInfoLayout.parse(damaged);
        expect((layout.descriptorCount, layout.name, layout.nameTableAt), (0, null, layout.descriptorsAt));
        expect(ViDoc.parse(damaged).emit(), orderedEquals(damaged));
        expect(
          () => ViDoc.parse(damaged).emit(payloadBySecRel: {0: u8(List.filled(9, 7))}),
          throwsA(isA<ViFormatException>()),
        );
      }
    });

    test('bytes after the last name stay in the name table and survive emit', () {
      final grown = u8([..._fixture(), 0xDE, 0xAD]);
      final layout = ViInfoLayout.parse(grown);
      expect(layout.name, 'fixture.vi');
      expect(layout.nameTable.sublist(layout.nameTable.length - 2), [0xDE, 0xAD]);
      expect(ViDoc.parse(grown).name, 'fixture.vi');
      expect(ViDoc.parse(grown).emit(), orderedEquals(grown));
    });
  });

  group('emit', () {
    test('rejects a secRel that is not a section start', () {
      expect(
        () => ViDoc.parse(_minimalVi()).emit(
          payloadBySecRel: {
            0: u8([9]),
          },
        ),
        throwsA(isA<ViFormatException>()),
      );
      expect(
        () => ViDoc.parse(_container([1, 2, 3, 4], const [])).emit(
          payloadBySecRel: {
            0: u8([9]),
          },
        ),
        throwsA(isA<ViFormatException>()),
      );
      expect(
        () => ViDoc.parse(_fixture()).emit(
          payloadBySecRel: {
            4: u8([9]),
          },
        ),
        throwsA(isA<ViFormatException>()),
      );
    });

    test('rebinds the descriptors of the sections an edit moves and keeps their names', () {
      final bytes = _fixture();
      final doc = ViDoc.parse(bytes);
      final out = doc.emit(
        payloadBySecRel: {
          0: u8([7, 7, 7, 7, 7, 7, 7, 7]),
        },
        realign: false,
      );
      final moved = ViDoc.parse(out);
      expect(moved.sections.map((s) => (s.tag, s.index, s.secRel)), [
        ('LVSR', 0, 0),
        ('LVSR', 1, 12),
        ('LIBN', 0, 20),
        ('FTAB', 0, 32),
      ]);
      expect(moved.sections.map((s) => s.stored), [
        [7, 7, 7, 7, 7, 7, 7, 7],
        [5, 6],
        'My.lvlib'.codeUnits,
        [9, 9, 9],
      ]);
      expect(moved.sections.map((s) => (s.sectionId, s.name)), doc.sections.map((s) => (s.sectionId, s.name)));
      expect(ViInfoLayout.parse(out).descriptorCount, 4);
      expect((moved.dataSize, moved.infoOffset), (doc.dataSize + 4, doc.infoOffset + 4));
      expect(
        doc.emit(
          payloadBySecRel: {
            0: u8([1, 2, 3, 4]),
          },
        ),
        orderedEquals(bytes),
      );
    });

    test('realigns the sections after one that changes length', () {
      final out = ViDoc.parse(_fixture()).emit(
        payloadBySecRel: {
          0: u8([7]),
        },
      );
      expect(ViDoc.parse(out).sections.map((s) => s.secRel), [0, 8, 16, 28]);
      expect(out.sublist(32, 32 + 8), [0, 0, 0, 1, 7, 0, 0, 0]);
    });

    test('refuses to move a section when the descriptors do not run from the block list to the name table', () {
      final unproven = _fixture();
      final infoAt = ByteData.sublistView(unproven).getUint32(RsrcLayout.infoOffset);
      final nameTableAt = ViInfoLayout.parse(unproven).nameTableAt;
      ByteData.sublistView(unproven).setUint32(infoAt + RsrcLayout.nameTableRel, nameTableAt + 1);
      expect(ViInfoLayout.parse(unproven).descriptorCount, 0);
      final doc = ViDoc.parse(unproven);
      expect(doc.emit(), orderedEquals(unproven));
      expect(
        () => doc.emit(
          payloadBySecRel: {
            0: u8([7, 7, 7, 7, 7, 7, 7, 7]),
          },
          realign: false,
        ),
        throwsA(isA<ViFormatException>()),
        reason: 'a section moved that no located descriptor accounts for must refuse, not silently desync',
      );
    });

    test('the data area splits into sections behind their length words and gaps verbatim', () {
      final doc = ViDoc.parse(_fixture());
      expect(doc.dataSegments.map((s) => s is ViSectionData ? s.secRel : null), [0, 8, null, 16, 28]);
      expect(doc.dataSegments.map((s) => s.bytes), [
        [1, 2, 3, 4],
        [5, 6],
        [0, 0],
        'My.lvlib'.codeUnits,
        [9, 9, 9],
      ]);
      final edited = doc.emit(
        payloadBySecRel: {
          28: u8([7, 7, 7, 7, 7]),
        },
        realign: false,
      );
      expect(edited.sublist(32 + 28, 32 + 28 + 9), [0, 0, 0, 5, 7, 7, 7, 7, 7], reason: 'length prefix recomputed');
    });

    test('a document over loose sections has no file to write into', () {
      final doc = ViDoc.ofSections([
        sec('vers', [1, 2]),
      ]);
      expect(doc.hasContainer, isFalse);
      expect(doc.sections.single.stored, [1, 2]);
      expect(doc.emit, throwsStateError);
    });
  });
}
