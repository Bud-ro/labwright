import 'dart:typed_data';

import 'package:labwright_rsrc/next_testing.dart';

export 'package:labwright_rsrc/next_testing.dart';

const _word = 4;
const int _rootClass = 0x7e;
const int _savedRecordLength = 96;
const List<int> _versionWord = [0x08, 0x60, 0x80, 0x00];
const List<int> _region = [0, 0];
const List<int> _firstTopLevelType = [0, 1];

List<int> heapBody(List<int> records) => [
  ...(ByteData(_word)..setUint32(0, records.length)).buffer.asUint8List(),
  ...records,
];

List<int> _rootRecords() => [
  0x10, 0x19, 0x02, 0xfe, _rootClass >> 8, _rootClass & 0xff, 0xfd, 0, 1, //
  0xc4, 0x2d, 0x08, 0, 0, 0, 0, 0, 100, 0, 100, //
  0x08, 0x19,
];

Uint8List demoViImage({
  String name = 'demo.vi',
  List<FixtureSection> extra = const [],
}) => rsrcImage([
  FixtureSection('LVSR', Uint8List(_savedRecordLength), name: name),
  FixtureSection('vers', [..._versionWord, ..._region, ...pascal('8.6'), 0]),
  FixtureSection('FPHb', heapBody(_rootRecords())),
  FixtureSection('BDHb', heapBody(_rootRecords())),
  const FixtureSection('CONP', _firstTopLevelType),
  const FixtureSection('LIvi', const []),
  ...extra,
]);

Uint8List namedViImage(String name) => rsrcImage([
  FixtureSection('LVSR', Uint8List(_savedRecordLength), name: name),
]);
