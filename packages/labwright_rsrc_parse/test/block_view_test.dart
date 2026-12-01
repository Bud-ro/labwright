import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:labwright_rsrc_parse/src/doc/native_doc.dart' show checkBlockNative;
import 'package:test/test.dart';

Uint8List u8(List<int> bytes) => Uint8List.fromList(bytes);

final Uint8List _png1x1 = Uint8List.fromList(const [
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
  0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae,
  0x42, 0x60, 0x82,
]);

void main() {
  test('a view of loose bytes reads and writes its fields in place, and a body that does not fit throws', () {
    final bytes = u8([0, 0, 0, 5]);
    final muid = ViMaxUid(bytes);
    expect(muid.maxUid, 5);
    muid.maxUid = 9;
    expect(bytes, [0, 0, 0, 9]);
    expect(muid.serialize(), bytes);
    expect(() => ViMaxUid(u8([0, 0, 5])), throwsA(isA<ViFormatException>()));
    expect(() => ViSignature(u8([1, 2, 3])), throwsA(isA<ViFormatException>()));
    expect(ViTitle(u8([2, 0x48, 0x69])).text, 'Hi');
    final scsr = ViSourceSignature(u8([9, 0, 0, 0, for (var i = 0; i < 16; i++) i]));
    expect((scsr.version, scsr.digest.first, scsr.digest.length), (9, 0, 16));
    final dldr = ViDldrRecord(u8([0, 0, 0, 1, ...List.filled(24, 0)]));
    expect((dldr.length, dldr[0], dldr[6]), (7, 1, 0));
    expect(() => dldr[7], throwsRangeError);
  });

  test('loose bytes are held to the layout of their tag without a document, by a version where one is read', () {
    final tagged = u8([0, 0, 0, 1, 0, 0, 0, 1, 0x41, 0, 0, 0, 0]);
    const version = ViVersionWord(major: 20, minor: 0, patch: 0, stage: 0x80, build: 0);
    (BlockLayout, BlockFault) held(String tag, Uint8List body, {ViVersionWord? version}) {
      final checked = checkBlockNative(fourCcWord(tag), body, version: version?.word);
      return (checked.layout, checked.fault);
    }

    expect(held('VITS', tagged, version: version), (BlockLayout.tagStore, BlockFault.none));
    expect(held('VITS', tagged), (BlockLayout.tagStore, BlockFault.version));
    expect(held('VITS', u8([0, 0, 0, 0])), (BlockLayout.tagStore, BlockFault.none));
    expect(held('MUID', u8([0, 0, 0, 5, 7])), (BlockLayout.maxUid, BlockFault.tail));
    expect(held('ZZZZ', u8([1])), (BlockLayout.none, BlockFault.none));
  });

  test('a view of a parsed section reads the row the parse gave it; another tag is decoded as loose bytes', () {
    final doc = ViDoc.loose([
      (tag: 'TITL', bytes: u8([2, 0x48, 0x69])),
      (tag: 'ZZZZ', bytes: u8([0, 7])),
      (tag: 'CPD2', bytes: u8([0, 7, 0])),
    ]);
    final rows = doc.tables.blockDecode;
    expect(rows.layout, [BlockLayout.title.index, BlockLayout.none.index, BlockLayout.connectorPaneData.index]);
    expect(rows.fault, [BlockFault.none.index, BlockFault.none.index, BlockFault.tail.index]);
    expect(rows.faultAt[2], 2);
    expect(rows.end, [3, 0, 2]);
    expect(rows.undecoded, [0, 0, 0]);
    final title = ViTitle.ofSection(doc.sections[0]);
    expect((title.text, identical(title.section, doc.sections[0])), ('Hi', true));
    final loose = ViConnectorPaneData.ofSection(doc.sections[1]);
    expect((loose.typeIndex, identical(loose.section, doc.sections[1])), (7, false));
    expect(() => ViConnectorPaneData.ofSection(doc.sections[2]), throwsA(isA<ViFormatException>()));
  });

  test('a picture is viewed in the form its body takes, and counted through the library', () {
    final header =
        (ByteData(46)
              ..setUint16(4, 1)
              ..setUint16(6, 1)
              ..setUint16(8, 24)
              ..setInt32(22, -1)
              ..setUint16(30, 1)
              ..setUint16(32, 1)
              ..setUint16(34, 24))
            .buffer
            .asUint8List();
    final stream = ViChunkStream(_png1x1);
    expect(stream, isA<ViPngStream>());
    expect((stream.width, stream.height), (1, 1));
    final chunks = (stream as ViPngStream).chunks;
    expect([for (final chunk in chunks) fourCcText(chunk.type)], ['IDAT', 'IEND']);
    expect((chunks[0].length, chunks[0].data.length, chunks[1].crc), (10, 10, 0xae426082));
    final image = ViDataSpaceImage(u8([...header, ..._png1x1, 0xaa]));
    expect(image, isA<ViDataSpacePng>());
    expect((image.width, image.depth, image.pngOffset), (1, 24, 46));
    expect(image.png, _png1x1);
    expect(image.trailer, [0xaa]);
    expect(ViDataSpaceImage(u8([...header, 0, 0, ..._png1x1])).pngOffset, 48);
    final counted = imageAccounting('DSIM', u8([...header, ..._png1x1, 0xaa]))!;
    expect((counted.modelBytes, counted.copiedBytes), (46 + _png1x1.length - 10, 10 + 1));
    expect((counted.chunkCount, counted.crcVerified), (3, 3));
    expect((counted.compressedContentBytes, counted.inflatedContentBytes), (10, 5));
    expect(imageAccounting('MUID', u8([0, 0, 0, 1])), isNull);
    expect(() => imageAccounting('MNGI', u8([1, 2, 3])), throwsA(isA<ViFormatException>()));
    expect(() => ViChunkStream(u8([..._png1x1, 0])), throwsA(isA<ViFormatException>()));
  });

  test('a declared tag has its view as decoder, its layout and a docs row per field', () {
    expect(BlockTag.rtsg.decode!(Uint8List(16)), isA<ViSignature>());
    expect(
      (BlockTag.obsg.layout, BlockTag.muid.layout),
      (ViSignature.layout, ViMaxUid.layout),
    );
    expect(blockFieldDocs[BlockTag.scsr]!.map((doc) => (doc.name, doc.type)), [
      ('version', 'u32le'),
      ('digest', 'u8[16]'),
    ]);
  });

  test('the derived getters of the views read their fields', () {
    expect(ViStringBlock(u8([0, 0, 0, 3, 0x61, 0xe9, 0x93])).text, 'a\u00e9\u0093');
    expect(() => ViStringBlock(u8([0, 0, 0, 6, 0x41])), throwsA(isA<ViFormatException>()));
    final cout = ViCoutRecord(u8([0, 0, 0, 1, 0xe2, 0x4d, 0x4e, 0x32, 0xb4, 0x55, 0xad, 0xf7]));
    expect((cout.timestamp, cout.time), (0xe24d4e32, DateTime.utc(2024, 4, 23, 11, 38, 26)));
    final digests = Uint8List.fromList([for (var i = 0; i < 48; i++) i]);
    final password = ViPasswordRecord(digests);
    expect((password.digest2[0], password.digest3![0], password.isUnprotected), (16, 32, false));
    expect(ViPasswordRecord(Uint8List.sublistView(digests, 0, 32)).digest3, isNull);
    expect(ViPasswordRecord(u8([...emptyPasswordDigest, ...emptyPasswordDigest])).isUnprotected, isTrue);
    final ids = ViNodeUidSet(u8([0, 0, 3, 0xae, 0, 0, 3, 0xc4, 0, 0, 5, 9]));
    expect((ids.length, ids[0], ids.contains(0x3c4), ids.contains(0x3c5)), (3, 0x3ae, true, false));
    final pairs = ViUidValueTable(u8([0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 8]));
    expect((pairs.pairCount, pairs[1].uid, pairs[1].value), (2, 7, 8));
    final entry = ViAlignTable(u8([0, 0, 0, 1, 0, 0, 0, 0x41, 0, 0, 0, 9, 1]))[0];
    expect((entry.unknown0.last, entry.unknown4.last, entry.unknown8.single), (0x41, 9, 1));
    final page = ByteData(132)
      ..setUint16(28, 767, Endian.little)
      ..setUint16(30, 587, Endian.little)
      ..setFloat32(92, 0.25, Endian.little)
      ..setFloat32(96, 0.25, Endian.little)
      ..setFloat32(100, 0.25, Endian.little)
      ..setFloat32(104, 0.25, Endian.little)
      ..setUint32(128, 7, Endian.little);
    final print = ViPrintRecord(page.buffer.asUint8List());
    expect(
      (print.length, print[32], print.printablePoints, print.margins),
      (33, 7, (767, 587), (0.25, 0.25, 0.25, 0.25)),
    );
    expect(print.paperInches, (587 / 72 + 0.5, 767 / 72 + 0.5));
    final entries = ViSectionEntry(u8([0, 0, 0, 5]));
    expect((entries.value, entries.extra, ViSectionEntry(u8([0, 0, 0, 5, 0, 0, 0, 7])).extra), (5, null, 7));
  });
}
