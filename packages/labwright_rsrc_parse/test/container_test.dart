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

Uint8List _fixture({Set<String> embeddedTags = const {}}) => buildRsrc([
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
], embeddedTags: embeddedTags);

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
      expect(ViDoc.parse(_minimalVi()).emit(), orderedEquals(_minimalVi()));
      expect(ViDoc.parse(_minimalVi()).blocks, isEmpty);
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

    test('the block table holds every entry present, the one past the stored count included', () {
      final doc = ViDoc.parse(_fixture());
      expect(doc.blocks, [
        (tag: 'LVSR', sectionCountMinus1: 1, descRel: 0x28),
        (tag: 'LIBN', sectionCountMinus1: 0, descRel: 0x28 + 40),
        (tag: 'FTAB', sectionCountMinus1: 0, descRel: 0x28 + 60),
      ]);
      expect(ByteData.sublistView(doc.file, doc.infoOffset).getUint32(0x34), 2, reason: 'stored count stays count-1');
    });

    test('embedded sections follow the own ones; the stored and inflated payloads are views', () {
      final doc = ViDoc.parse(_fixture(embeddedTags: {'LIBN'}));
      expect(doc.sections.map((s) => (s.tag, s.index, s.space)), [
        ('LVSR', 0, SectionSpace.own),
        ('LVSR', 1, SectionSpace.own),
        ('FTAB', 0, SectionSpace.own),
      ]);
      expect(doc.embeddedSections.map((s) => (s.tag, s.space)), [('LIBN', SectionSpace.embedded)]);
      expect(String.fromCharCodes(doc.embeddedSections.single.stored), 'My.lvlib');
      expect(doc.sections.first.bytes, viewOf(Uint8List.sublistView(doc.file, 36, 40)));
      expect(doc.sections.map((s) => s.secRel), [0, 8, 28]);
    });
  });

  group('ViInfoLayout', () {
    test('locates the header copy, blockListRel and reserved fields', () {
      final info = Uint8List(0x40);
      _stampHeader(info);
      ByteData.sublistView(info)
        ..setUint32(0x28, 0x20)
        ..setUint32(0x2c, 0x34)
        ..setUint32(0x30, 0x0810);
      final layout = _layout(info);
      expect((layout.blockListRel, String.fromCharCodes(layout.info, 8, 12)), (0x34, 'LVIN'));
      expect(layout.reservedA, hasLength(0x2c - 32));
      expect(layout.reservedB, hasLength(0x34 - 0x30));
      expect((ByteData.sublistView(layout.reservedA).getUint32(8), layout.viNameOffset), (0x20, 0x0810));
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

    test('reads the count and 12-byte entries of the block list', () {
      final region = u8([
        0, 0, 0, 2, //
        ...'LVSR'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0x10,
        ...'BDHb'.codeUnits, 0, 0, 0, 1, 0, 0, 0, 0x40,
      ]);
      final info = Uint8List(0x34 + region.length)..setRange(0x34, 0x34 + region.length, region);
      _stampHeader(info);
      ByteData.sublistView(info).setUint32(0x2c, 0x34);
      final layout = _layout(info);
      expect(layout.blockCount, 2);
      expect((layout.entry(0).tag, layout.entry(0).descRel), ('LVSR', 0x10));
      expect((layout.entry(1).tag, layout.entry(1).sectionCountMinus1), ('BDHb', 1));
      expect((layout.blockListLength, layout.hasFinalEntry), (region.length, false));
    });

    test('recovers the entry past the stored count; skips a non-printable tag', () {
      ViInfoLayout layoutWith(List<int> trailing) {
        final region = u8([
          0, 0, 0, 1, //
          ...'LVSR'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0x10,
          ...trailing,
        ]);
        final info = Uint8List(0x34 + region.length)..setRange(0x34, 0x34 + region.length, region);
        _stampHeader(info);
        ByteData.sublistView(info).setUint32(0x2c, 0x34);
        return _layout(info);
      }

      final withFinal = layoutWith([...'FTAB'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0x20]);
      expect((withFinal.blockCount, withFinal.hasFinalEntry), (1, true));
      expect((withFinal.entry(1).tag, withFinal.entry(1).descRel), ('FTAB', 0x20));
      expect(withFinal.blockListLength, 4 + 2 * 12);

      final nameTable = layoutWith(List.filled(12, 0));
      expect((nameTable.hasFinalEntry, nameTable.blockListLength), (false, 4 + 12));
      expect(layoutWith(const []).hasFinalEntry, isFalse, reason: 'out of range');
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

    test('reads the five words of each descriptor and the pre-gap; a poked word survives emit', () {
      for (final (embeddedTags, flags) in const [
        (<String>{}, 0),
        ({'LIBN'}, 0xFFFFFFFF),
      ]) {
        final bytes = _fixture(embeddedTags: embeddedTags);
        final layout = ViInfoLayout.parse(bytes);
        expect((layout.descriptorCount, layout.preGapWord0, layout.preGapFlags), (3, 0, flags));
        expect([for (var i = 0; i < 3; i++) layout.descriptor(i).secRel], [0, 8, 16]);
        expect(layout.descriptor(2).word16, embeddedTags.isEmpty ? 0xFFFFFFFF : 0);
        expect(layout.descriptor(0), (word0: 0, secRel: 0, word8: 0, nameRef: 0, word16: 0xFFFFFFFF));
      }
      final poked = _fixture();
      final at = ByteData.sublistView(poked).getUint32(16) + ViInfoLayout.parse(poked).descriptorsAt;
      ByteData.sublistView(poked)
        ..setUint32(at, 0xAABBCCDD)
        ..setUint32(at + 8, 0x1234)
        ..setUint32(at + 12, 0x55);
      expect(
        ViInfoLayout.parse(poked).descriptor(0),
        (word0: 0xAABBCCDD, secRel: 0, word8: 0x1234, nameRef: 0x55, word16: 0xFFFFFFFF),
      );
      expect(ViDoc.parse(poked).emit(), orderedEquals(poked));
    });

    test('peels the VI name; the header value only from the canonical 12-byte header', () {
      ViInfoLayout tailed(List<int> tail) {
        final info = Uint8List(0x38 + tail.length)..setRange(0x38, 0x38 + tail.length, tail);
        _stampHeader(info);
        ByteData.sublistView(info).setUint32(0x2c, 0x34);
        return _layout(info);
      }

      final short = tailed([0x00, 0x01, 0x02, 0x03, ...pascal('Foo.vi')]);
      expect(short.name, 'Foo.vi');
      expect(short.nameTableHeader, orderedEquals([0x00, 0x01, 0x02, 0x03]));
      expect(short.nameTableSecRel, isNull, reason: 'header not the canonical 12 bytes');
      expect(short.nameRecord, orderedEquals(pascal('Foo.vi')));

      final canon = tailed([0, 0, 0, 0, 0, 0, 0x4d, 0x40, 0, 0, 0, 0, ...pascal('X.vi')]);
      expect((canon.nameTableHeader.length, canon.nameTableSecRel, canon.name), (12, 0x4d40, 'X.vi'));

      final none = tailed([0x05, 0xFF, 0xFE, 0x00]);
      expect(none.name, isNull);
      expect(none.nameRecord, isEmpty);
      expect(none.nameTableRest, isEmpty);
      expect(none.nameTableHeader, orderedEquals([0x05, 0xFF, 0xFE, 0x00]));
    });

    test('a name the subheader places before the end leaves the bytes after it as the rest', () {
      final bytes = _fixture();
      final grown = u8([...bytes, 0xDE, 0xAD]);
      final layout = ViInfoLayout.parse(grown);
      expect(layout.name, 'fixture.vi');
      expect(layout.nameTableRest, [0xDE, 0xAD]);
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

    test('rebinds the descriptors and the final entry of the sections an edit moves', () {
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
      final layout = ViInfoLayout.parse(out);
      expect((layout.finalEntrySecRel, layout.nameTableSecRel), (32, 32));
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

    test('refuses to move a section no descriptor accounts for', () {
      final unproven = _fixture();
      final infoAt = ByteData.sublistView(unproven).getUint32(16);
      final finalEntry = infoAt + 0x34 + 4 + 2 * 12;
      final libnDescriptor = ViInfoLayout.parse(unproven).descriptorsAt + 2 * 20;
      ByteData.sublistView(unproven)
        ..setUint32(finalEntry + 8, libnDescriptor + 8 - 0x3c)
        ..setUint32(infoAt + libnDescriptor + 12, 28);
      expect(ViInfoLayout.parse(unproven).finalEntrySecRel, isNull);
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
        reason: 'a section moved that no descriptor accounts for must refuse, not silently desync',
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
