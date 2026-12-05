import 'dart:convert';
import 'dart:typed_data';

final class FixtureSection {
  const FixtureSection(this.tag, this.payload, {this.id = 0, this.name});
  final String tag;
  final List<int> payload;
  final int id;
  final String? name;
}

const _magic = 'RSRC\r\n';
const _headerLength = 32;
const _formatAt = 6;
const _format = 3;
const _kindAt = 8;
const _creatorAt = 12;
const _infoOffsetAt = 16;
const _infoSizeAt = 20;
const _dataOffsetAt = 24;
const _dataSizeAt = 28;
const _reservedWords = [0, 0, 32];
const _blockListRel = 0x34;
const _word = 4;
const _blockEntryLength = 12;
const _descriptorLength = 20;
const _unnamed = 0xffffffff;

Uint8List rsrcImage(
  List<FixtureSection> sections, {
  String kind = 'LVIN',
  String creator = 'LBVW',
}) {
  final out = BytesBuilder()..add(Uint8List(_headerLength));
  void word(int v) =>
      out.add((ByteData(_word)..setUint32(0, v)).buffer.asUint8List());
  final rels = <int>[];
  for (final s in sections) {
    rels.add(out.length - _headerLength);
    word(s.payload.length);
    out.add(s.payload);
    out.add(Uint8List((_word - out.length % _word) % _word));
  }
  final infoOffset = out.length;
  out.add(Uint8List(_headerLength));
  _reservedWords.forEach(word);
  word(_blockListRel);
  final nameTableRelAt = out.length;
  word(0);
  final tags = <String>[];
  for (final s in sections) {
    if (tags.isEmpty || tags.last != s.tag) tags.add(s.tag);
  }
  word(tags.length - 1);
  var descRel = _word + tags.length * _blockEntryLength;
  for (final t in tags) {
    final n = sections.where((s) => s.tag == t).length;
    out.add(latin1.encode(t));
    word(n - 1);
    word(descRel);
    descRel += n * _descriptorLength;
  }
  var nameAt = 0;
  for (var i = 0; i < sections.length; i++) {
    word(sections[i].id);
    if (sections[i].name case final name?) {
      word(nameAt);
      nameAt += 1 + name.length;
    } else {
      word(_unnamed);
    }
    word(0);
    word(rels[i]);
    word(0);
  }
  final nameTableRel = out.length - infoOffset;
  for (final s in sections) {
    if (s.name case final name?) {
      out.addByte(name.length);
      out.add(latin1.encode(name));
    }
  }
  final bytes = out.toBytes();
  final view = ByteData.sublistView(bytes);
  bytes.setAll(0, latin1.encode(_magic));
  view.setUint16(_formatAt, _format);
  bytes.setAll(_kindAt, latin1.encode(kind));
  bytes.setAll(_creatorAt, latin1.encode(creator));
  view.setUint32(_infoOffsetAt, infoOffset);
  view.setUint32(_infoSizeAt, bytes.length - infoOffset);
  view.setUint32(_dataOffsetAt, _headerLength);
  view.setUint32(_dataSizeAt, infoOffset - _headerLength);
  view.setUint32(nameTableRelAt, nameTableRel);
  bytes.setRange(infoOffset, infoOffset + _headerLength, bytes);
  return bytes;
}

List<int> counted(String text) => [
  ...(ByteData(_word)..setUint32(0, text.length)).buffer.asUint8List(),
  ...latin1.encode(text),
];

List<int> pascal(String text) => [text.length, ...latin1.encode(text)];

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
