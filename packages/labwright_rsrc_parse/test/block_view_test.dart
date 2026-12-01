import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

Uint8List u8(List<int> bytes) => Uint8List.fromList(bytes);

void main() {
  test('a view of loose bytes reads and writes its fields in place, and a body that does not fit throws', () {
    final bytes = u8([0, 0, 0, 5]);
    final muid = ViMaxUid(bytes);
    expect(muid.maxUid, 5);
    muid.maxUid = 9;
    expect(bytes, [0, 0, 0, 9]);
    expect(muid.serialize(), bytes);
    expect(serializeBlockPayload('MUID', bytes), bytes);
    expect(() => ViMaxUid(u8([0, 0, 5])), throwsA(isA<ViFormatException>()));
    expect(() => serializeBlockPayload('OBSG', u8([1, 2, 3])), throwsA(isA<ViFormatException>()));
    expect(ViTitle(u8([2, 0x48, 0x69])).text, 'Hi');
    final scsr = ViSourceSignature(u8([9, 0, 0, 0, for (var i = 0; i < 16; i++) i]));
    expect((scsr.version, scsr.digest.first, scsr.digest.length), (9, 0, 16));
    final dldr = ViDldrRecord(u8([0, 0, 0, 1, ...List.filled(24, 0)]));
    expect((dldr.length, dldr[0], dldr[6]), (7, 1, 0));
    expect(() => dldr[7], throwsRangeError);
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

  test('a declared tag has its view as decoder, its layout and a docs row per field', () {
    expect(BlockTag.rtsg.decode!(Uint8List(16)), isA<ViSignature>());
    expect(
      (BlockTag.ccsg.hasWriter, BlockTag.obsg.layout, BlockTag.muid.layout),
      (true, ViSignature.layout, ViMaxUid.layout),
    );
    expect(blockFieldDocs[BlockTag.scsr]!.map((doc) => (doc.name, doc.type)), [
      ('version', 'u32le'),
      ('digest', 'u8[16]'),
    ]);
  });
}
