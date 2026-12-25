import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart' show LwDocument;
import 'package:labwright_vi_inspector/src/bd_oracle.dart' show isSnippetBytes;
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/span_annotations.dart';

import 'rsrc_fixture.dart';

import '../../../tool/corpus.dart';

export '../../../tool/corpus.dart';

List<File> snippetCorpusPngs() => [
  for (final file in corpusFiles(corpusVi, '.png'))
    if (isSnippetBytes(file.readAsBytesSync())) file,
];

Future<void> pumpBody(
  WidgetTester tester,
  Widget body, {
  Size view = const Size(1000, 1000),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = view;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(body: body),
    ),
  );
  await tester.pump();
}

Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 500 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(finder, findsWidgets);
}

Future<void> loadRealTextFont() async {
  final loader = FontLoader('Selawik');
  var faces = 0;
  for (final name in ['selawk.ttf', 'selawkb.ttf']) {
    final file = File('assets/fonts/$name');
    if (!file.existsSync()) continue;
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    faces++;
  }
  expect(
    faces,
    2,
    reason:
        'both bundled Selawik faces must be readable at assets/fonts — run '
        'the tests from the app package root',
  );
  await loader.load();
}

Future<void> loadMonospaceFont() =>
    (FontLoader(monospace)..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/CascadiaMono-Regular.ttf').readAsBytesSync(),
            ),
          ),
        ))
        .load();

const int _crcPolynomial = 0xedb88320;
const int _crcBits = 8;
const int _crcInit = 0xffffffff;
const int _crcTableSize = 256;

final Uint32List _crcTable = () {
  final table = Uint32List(_crcTableSize);
  for (var n = 0; n < _crcTableSize; n++) {
    var c = n;
    for (var k = 0; k < _crcBits; k++) {
      c = c & 1 != 0 ? _crcPolynomial ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c;
  }
  return table;
}();

int crc32(Uint8List bytes, int start, int end) {
  var c = _crcInit;
  for (var i = start; i < end; i++) {
    c = _crcTable[(c ^ bytes[i]) & _byteMask] ^ (c >>> _crcBits);
  }
  return (c ^ _crcInit) & _crcInit;
}

Uint8List spliceNiVi(Uint8List png, Uint8List vi) {
  final chunk = Uint8List(12 + vi.length);
  final d = ByteData.sublistView(chunk);
  d.setUint32(0, vi.length);
  chunk.setAll(4, 'niVI'.codeUnits);
  chunk.setAll(8, vi);
  d.setUint32(8 + vi.length, crc32(chunk, 4, 8 + vi.length));
  final iend = png.length - 12;
  return Uint8List.fromList([
    ...png.sublist(0, iend),
    ...chunk,
    ...png.sublist(iend),
  ]);
}

List<int> open(int kind, int oid, {int tag = 0x19}) => [
  0x10,
  tag,
  0x02,
  0xfe,
  kind >> 8,
  kind & 0xff,
  0xfd,
  oid >> 8,
  oid & 0xff,
];
List<int> close([int tag = 0x19]) => [0x08, tag];
List<int> bounds(int t, int l, int b, int r) => [
  0xc4,
  0x2d,
  0x08,
  t >> 8,
  t & 0xff,
  l >> 8,
  l & 0xff,
  b >> 8,
  b & 0xff,
  r >> 8,
  r & 0xff,
];
List<int> caption(String s) => [0xc4, 0x22, s.length, ...s.codeUnits];

List<int> childRef(int oid) => [0x14, 0x19, 0x01, 0xfd, oid >> 8, oid & 0xff];

DiagramScene sceneFromRecords(List<int> records) {
  final doc = documentFromRecords(records);
  try {
    return DiagramScene.of(doc);
  } finally {
    doc.dispose();
  }
}

LwDocument documentFromRecords(List<int> records) =>
    LwDocument.parse(rsrcImage([FixtureSection('BDHb', heapBody(records))]));

const int _numberLead = 0x04;
const int _nibbleShift = 4;
const int _pageShift = 8;
const int _byteMask = 0xff;
const int _countedLead = 0xc4;
const int _referenceLead = 0x14;
const int _oidTag = 0xfd;
const int _childRef = 0x019;
const int _dcoRef = 0x04f;
const int attachedObjectRef = 0x289;
const int attachmentRef = 0x28a;
const int _objFlags = 0x0cb;
const int _termBounds = 0x129;
const int _lastSignalKind = 0x09f;
const int _wireTable = 0x1e7;
const int _terminalHolder = 0x15;
const int _primitiveTerminal = 0x30;
const int _signal = 0x17;
const int _terminalSize = 8;
const int sinkFlag = 0x8000;
const int fgColorAttribute = 0x06f;
const int backgroundColorAttribute = 0x028;
const int structColorAttribute = 0x119;
const int signalDouble = 0x10a;
const List<int> straightRightRoute = [2, 0x08];

List<int> numberRecord(int id, int width, int value) => [
  (width * 2) << _nibbleShift | (_numberLead + (id >> _pageShift)),
  id & _byteMask,
  for (var k = width - 1; k >= 0; k--) (value >> (8 * k)) & _byteMask,
];

List<int> countedRecord(int id, List<int> payload) => [
  _countedLead + (id >> _pageShift),
  id & _byteMask,
  payload.length,
  ...payload,
];

List<int> refRecord(int id, int oid) => [
  _referenceLead + (id >> _pageShift),
  id & _byteMask,
  0x01,
  _oidTag,
  oid >> _pageShift,
  oid & _byteMask,
];

List<int> colorRecord(int id, int rgb) => numberRecord(id, 4, rgb);

List<int> _rectBytes(int t, int l, int b, int r) => [
  for (final v in [t, l, b, r]) ...[
    (v >> _pageShift) & _byteMask,
    v & _byteMask,
  ],
];

List<int> holderRecords(int oid, int terminal, int flags, int top, int left) =>
    [
      ...open(_terminalHolder, oid),
      ...numberRecord(_objFlags, 4, flags),
      ...refRecord(_dcoRef, terminal),
      ...open(_primitiveTerminal, terminal),
      ...countedRecord(
        _termBounds,
        _rectBytes(top, left, top + _terminalSize, left + _terminalSize),
      ),
      ...refRecord(_childRef, oid),
      ...close(),
      ...close(),
    ];

List<int> signalRecords(
  int oid,
  List<int> ends, {
  List<int>? route,
  int? kind = signalDouble,
}) => [
  ...open(_signal, oid),
  for (final end in ends) ...refRecord(_childRef, end),
  if (kind != null) ...numberRecord(_lastSignalKind, 2, kind),
  if (route != null) ...countedRecord(_wireTable, route),
  ...close(),
];
