/// Fixtures for tests and demos.
library;

import 'dart:typed_data';

const Map<String, List<int>> _minimalPayloads = {
  'vers': [0x20, 0x00, 0x80, 0x00, 0, 0, 4, 0x32, 0x30, 0x2e, 0x30, 0],
  'CONP': [0, 1],
  'LIvi': [0, 1, 0x4c, 0x56, 0x49, 0x4e, 0, 0, 0, 0, 0, 3],
};

/// A small well-formed RSRC file: a header, one section per tag in [blocks], and an info area
/// that lists and describes them and names the first [name]. A `vers`, `CONP` or `LIvi` section
/// holds the shortest payload its decoder reads; any other is empty.
Uint8List minimalViBytes({
  String fileType = 'LVIN',
  List<String> blocks = const ['vers', 'FPHb', 'BDHb', 'CONP', 'LIvi'],
  String name = 'demo.vi',
}) {
  void be16(BytesBuilder b, int v) => b.add((ByteData(2)..setUint16(0, v)).buffer.asUint8List());
  void be32(BytesBuilder b, int v) => b.add((ByteData(4)..setUint32(0, v)).buffer.asUint8List());

  const rsrcMagic = [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a];
  const formatVersion = 3;
  const headerSize = 32;
  const alignment = 4;
  const blockListRel = 0x34;
  const blockEntrySize = 12;
  const descriptorSize = 20;
  const unnamed = 0xFFFFFFFF;

  final data = BytesBuilder();
  final secRels = <int>[];
  for (final tag in blocks) {
    final payload = _minimalPayloads[tag] ?? const <int>[];
    secRels.add(data.length);
    be32(data, payload.length);
    data
      ..add(payload)
      ..add(Uint8List(-payload.length % alignment));
  }
  final dataBytes = data.toBytes();
  final descriptorsAt = blockListRel + 4 + blocks.length * blockEntrySize;
  final nameTableAt = descriptorsAt + blocks.length * descriptorSize;
  final header = BytesBuilder()..add(rsrcMagic);
  be16(header, formatVersion);
  header
    ..add(fileType.codeUnits)
    ..add('LBVW'.codeUnits);
  be32(header, headerSize + dataBytes.length);
  be32(header, nameTableAt + 1 + name.length);
  be32(header, headerSize);
  be32(header, dataBytes.length);
  final headerBytes = header.toBytes();

  final info = BytesBuilder()..add(headerBytes);
  be32(info, 0);
  be32(info, 0);
  be32(info, headerSize);
  be32(info, blockListRel);
  be32(info, nameTableAt);
  be32(info, blocks.length - 1);
  for (final (index, tag) in blocks.indexed) {
    info.add(tag.codeUnits);
    be32(info, 0);
    be32(info, descriptorsAt - blockListRel + index * descriptorSize);
  }
  for (final (index, secRel) in secRels.indexed) {
    be32(info, 0);
    be32(info, index == 0 ? 0 : unnamed);
    be32(info, 0);
    be32(info, secRel);
    be32(info, 0);
  }
  info
    ..addByte(name.length)
    ..add(name.codeUnits);

  return (BytesBuilder()
        ..add(headerBytes)
        ..add(dataBytes)
        ..add(info.toBytes()))
      .toBytes();
}
