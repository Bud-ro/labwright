import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

void main() {
  test('extracts each block section with its exact bytes; empty container yields none', () {
    final rsrc = buildRsrc([
      (
        tag: 'vers',
        sections: [
          [1, 2, 3, 4],
          [9, 9],
        ],
      ),
      (
        tag: 'BDHb',
        sections: [
          [0xde, 0xad, 0xbe, 0xef, 0x10],
        ],
      ),
    ]);
    final secs = readViSections(rsrc);
    expect(secs.map((s) => '${s.tag}#${s.index}'), ['vers#0', 'vers#1', 'BDHb#0']);
    expect(secs[0].bytes, [1, 2, 3, 4]);
    expect(secs[1].bytes, [9, 9]);
    expect(secs[2].bytes, [0xde, 0xad, 0xbe, 0xef, 0x10]);
    expect(readViSections(buildRsrc(const [])), isEmpty);
  });

  test('LIBN and VINS are sections like any other, whichever section carries the name', () {
    final nested = buildRsrc([
      (
        tag: 'vers',
        sections: [
          [9, 9],
        ],
      ),
    ]);
    final rsrc = buildRsrc([
      (
        tag: 'vers',
        sections: [
          [1, 2, 3, 4],
        ],
      ),
      (
        tag: 'LIBN',
        sections: [
          [0, 0, 0, 1, ...pascal('My.lvlib')],
        ],
      ),
      (
        tag: 'VINS',
        sections: [
          [0, 0, 0, 2, ...List.filled(512, 0)],
          nested,
          nested,
        ],
      ),
      (
        tag: 'LVSR',
        sections: [
          [0, 0],
        ],
      ),
    ]);
    expect(readViSections(rsrc).map((s) => '${s.tag}#${s.index}'), [
      'vers#0',
      'LIBN#0',
      'VINS#0',
      'VINS#1',
      'VINS#2',
      'LVSR#0',
    ]);
    expect(readOwningLibraryNames(rsrc), ['My.lvlib']);
    expect(readEmbeddedVis(rsrc).map((vi) => (vi.name, vi.sizeBytes)), List.filled(2, ('fixture.vi', nested.length)));
    final info = ViContainer.parse(rsrc).parsedInfoArea;
    expect(info.descriptors.map(info.nameOf), [null, null, null, null, null, 'fixture.vi']);
  });

  test('the section before one named past the start of the name table is listed', () {
    final rsrc = buildRsrc(
      [
        (
          tag: 'LVSR',
          sections: [
            [1],
          ],
        ),
        (
          tag: 'CONP',
          sections: [
            [2],
          ],
        ),
        (
          tag: 'FPRT',
          sections: [
            [3],
          ],
        ),
      ],
      name: 'Facade.vi',
      alsoNamed: {'FPRT': 'FP Rect'},
    );
    expect(readViSections(rsrc).map((s) => (s.tag, s.bytes.single)), [('LVSR', 1), ('CONP', 2), ('FPRT', 3)]);
    final info = ViContainer.parse(rsrc).parsedInfoArea;
    expect(info.descriptors.map(info.nameOf), ['Facade.vi', null, 'FP Rect']);
    expect(info.descriptors.last.nameOffset, 10);
  });

  test('readViSections returns bytes as-stored — inflation happens later in videcode', () {
    final payload = [0, 0, 0, 8, 0x78, 0x9c, 1, 2, 3, 4];
    final secs = readViSections(
      buildRsrc([
        (tag: 'BDEx', sections: [payload]),
      ]),
    );
    expect(secs.single.bytes, payload, reason: 'a zlib-looking payload is returned untouched');
  });

  group('inflateSection', () {
    test('inflates a [size][zlib] heap section back to the original bytes', () {
      final payload = List<int>.generate(2000, (i) => (i * 7) % 251);
      final dec = inflateSection(sec('BDEx', compressedSection(payload)));
      expect((dec.wasCompressed, dec.tag), (true, 'BDEx'));
      expect(dec.bytes, payload);
    });

    test('uncompressed passes through; corrupt zlib and size-mismatch fall back to raw, never throw', () {
      final raw = u8([1, 2, 3, 4, 5]);
      final dec = inflateSection(sec('CONP', raw));
      expect(dec.wasCompressed, isFalse);
      expect(dec.bytes, raw);

      final corrupt = u8([0, 0, 0, 99, 0x78, 0x9c, 1, 2, 3]);
      final c = inflateSection(sec('X', corrupt));
      expect(c.wasCompressed, isFalse);
      expect(c.bytes, corrupt);

      final wrongSize = u8([
        0,
        0,
        3,
        0xe7,
        ...const ZLibEncoder().encode([1, 2, 3]),
      ]);
      expect(inflateSection(sec('Y', wrongSize)).wasCompressed, isFalse, reason: 'declared 999 != inflated 3');
    });
  });

  group('inflateSections', () {
    test('sections aliasing one envelope stop inflating once their stored bytes pass the file length', () {
      const aliases = 40, blockListRel = 0x34;
      final envelope = compressedSection(List<int>.generate(2000, (i) => (i * 7) % 251));
      final infoAt = 32 + 4 + envelope.length;
      final file = Uint8List(infoAt + blockListRel + 4 + 12 + aliases * 20);
      final view = ByteData.sublistView(file);
      file.setRange(0, 6, 'RSRC\r\n'.codeUnits);
      view
        ..setUint32(16, infoAt)
        ..setUint32(20, file.length - infoAt)
        ..setUint32(24, 32)
        ..setUint32(28, 4 + envelope.length)
        ..setUint32(32, envelope.length)
        ..setUint32(infoAt + 0x2c, blockListRel)
        ..setUint32(infoAt + blockListRel + 8, aliases - 1)
        ..setUint32(infoAt + blockListRel + 12, 4 + 12);
      file
        ..setRange(36, 36 + envelope.length, envelope)
        ..setRange(infoAt + blockListRel + 4, infoAt + blockListRel + 8, 'BDHb'.codeUnits);
      final decoded = decodeSections(file);
      expect(decoded.map((d) => d.section.dataOffset).toSet(), {0});
      expect((decoded.length, decoded.first.wasCompressed, decoded.last.wasCompressed), (aliases, true, false));
      expect(decoded.last.bytes, envelope);
    });

    test('envelopes stop inflating once the lengths they declare pass 64 MiB', () {
      final envelope = deflateHeapPayload(Uint8List(24 * 1024 * 1024));
      final decoded = inflateSections([
        for (var i = 0; i < 3; i++) ViSection(tag: 'BDHb', index: i, dataOffset: i, bytes: envelope),
      ], fileLength: envelope.length * 3);
      expect(decoded.map((d) => d.wasCompressed), [true, true, false]);
    });
  });

  test('readViSections and decodeSections are total over arbitrary and RSRC-magic-prefixed bytes', () {
    expectTotal(17, 5000, 256, (b) => expect(readViSections(b), isA<List<ViSection>>()));
    expectTotal(3, 3000, 300, (b) => expect(decodeSections(b), isA<List<DecodedSection>>()));
    final rng = Random(4);
    for (var i = 0; i < 5000; i++) {
      final b = Uint8List(32 + rng.nextInt(512));
      b.setRange(0, 6, const [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a]);
      for (var j = 6; j < b.length; j++) {
        b[j] = rng.nextInt(256);
      }
      try {
        readViSections(b);
      } on ViFormatException catch (_) {
      } catch (e) {
        fail('leaked ${e.runtimeType}: $e');
      }
    }
  });
}
