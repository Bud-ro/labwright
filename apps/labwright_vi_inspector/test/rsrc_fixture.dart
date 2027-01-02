import 'dart:typed_data';

import 'package:labwright_rsrc/testing.dart';

export 'package:labwright_rsrc/testing.dart';

const _word = 4;
const int _savedRecordLength = 96;

List<int> heapBody(List<int> records) => [
  ...(ByteData(_word)..setUint32(0, records.length)).buffer.asUint8List(),
  ...records,
];

Uint8List namedViImage(String name) => rsrcImage([
  FixtureSection('LVSR', Uint8List(_savedRecordLength), name: name),
]);
