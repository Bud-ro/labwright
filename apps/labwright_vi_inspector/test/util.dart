import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart' as lw;
import 'package:labwright_vi_inspector/src/bd_oracle.dart' show isSnippetBytes;
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/span_annotations.dart';

import 'rsrc_fixture.dart';

import '../../../tool/corpus.dart';

export '../../../tool/corpus.dart';

Future<Uint8List> imageToPng(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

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

DiagramScene sceneFromRecords(List<int> records) =>
    DiagramScene.of(documentFromRecords(records));

lw.LwDocument documentFromRecords(List<int> records) =>
    lw.LwDocument.parse(rsrcImage([FixtureSection('BDHb', heapBody(records))]));

const int _byteMask = 0xff;
const int _oidTag = 0xfd;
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

List<int> _header(
  int id,
  int scope, {
  bool attributes = false,
  int content = 0,
}) {
  final v = id | scope << 10 | (attributes ? 1 : 0) << 12 | content << 13;
  return [v >> 8, v & _byteMask];
}

const int _open = 0;
const int _leafScope = 1;
const int _closeScope = 2;
const int _counted = 6;
const int _rootTag = 0x18;
const int _elementTag = 0x19;
const int _rootClass = 0x7e;
const int _frameField = 0x0f5;
const int _frameClass = 0x1b;
const int _objectsField = 0x14e;
const int _signalsField = 0x108;
const int _terminalsField = 0x12b;
const int _labelField = 0x09e;
const int _textField = 0x12d;
const int _textClass = 0x001;
const int _boundsField = 0x02d;
const int _modeField = 0x021;
const int _textTextField = 0x022;
const int _textBackgroundField = 0x024;
const int _textLabelClass = 0x0a;
const int _frameOid = 0x7f00;
const List<int> _noBackground = [0x01, 0x00, 0x00, 0x00];

List<int> leaf(int id, List<int> bytes) => [
  ..._header(
    id,
    _leafScope,
    content: bytes.length <= 4 ? bytes.length : _counted,
  ),
  if (bytes.length > 4) bytes.length,
  ...bytes,
];

List<int> fewestBytes(int v) {
  final len = v >= -0x80 && v < 0x80
      ? 1
      : v >= -0x8000 && v < 0x8000
      ? 2
      : v >= -0x800000 && v < 0x800000
      ? 3
      : 4;
  return [for (var k = len - 1; k >= 0; k--) (v >> (8 * k)) & _byteMask];
}

List<int> numberField(int id, int value) => leaf(id, fewestBytes(value));

List<int> rectField(int id, int t, int l, int b, int r) => leaf(id, [
  for (final v in [t, l, b, r]) ...[(v >> 8) & _byteMask, v & _byteMask],
]);

List<int> boundsField(int t, int l, int b, int r) =>
    rectField(_boundsField, t, l, b, r);

List<int> objectNode(int id, int cls, int oid, List<int> body) => [
  ..._header(id, _open, attributes: true),
  2,
  0xfe,
  cls >> 8,
  cls & _byteMask,
  _oidTag,
  oid >> 8,
  oid & _byteMask,
  ...body,
  ..._header(id, _closeScope),
];

List<int> element(int cls, int oid, List<int> body) =>
    objectNode(_elementTag, cls, oid, body);

List<int> listField(int id, List<List<int>> items) => [
  ..._header(id, _open, attributes: true),
  1,
  0xfb,
  items.length >> 8,
  items.length & _byteMask,
  for (final i in items) ...i,
  ..._header(id, _closeScope),
];

List<int> referenceNode(int id, int oid) => [
  ..._header(id, _leafScope, attributes: true),
  1,
  _oidTag,
  oid >> 8,
  oid & _byteMask,
];

List<int> textRecord(String text) => [
  ..._header(_textField, _open, attributes: true),
  1,
  0xfe,
  _textClass >> 8,
  _textClass & _byteMask,
  ...numberField(_modeField, 0),
  if (text.isNotEmpty) ...leaf(_textTextField, text.codeUnits),
  ...leaf(_textBackgroundField, _noBackground),
  ..._header(_textField, _closeScope),
];

const int _imageField = 0x08d;
const int _imageClass = 0x258;
const int _imageResIdField = 0x01f;
const int _docBoundsField = 0x05f;
const int _pBoundsField = 0x0d6;
const int _dBoundsField = 0x04c;
const int _memberListField = 0x055;

List<int> rootBounds() => [
  ...rectField(_pBoundsField, 0, 0, 0, 0),
  ...rectField(_dBoundsField, 0, 0, 0, 0),
];

List<int> cosmImage() => [
  ..._header(_imageField, _open, attributes: true),
  1,
  0xfe,
  _imageClass >> 8,
  _imageClass & _byteMask,
  ...numberField(_imageResIdField, 0),
  ..._header(_imageField, _closeScope),
];

List<int> labelNode(
  int id,
  int oid,
  String text,
  (int, int, int, int) rect, {
  List<int> fields = const [],
}) => objectNode(id, _textLabelClass, oid, [
  ...boundsField(rect.$1, rect.$2, rect.$3, rect.$4),
  ...cosmImage(),
  ...fields,
  ...textRecord(text),
]);

List<int> labelField(int oid, String text, (int, int, int, int) rect) =>
    labelNode(_labelField, oid, text, rect);

List<int> terminalsField(List<List<int>> holders) =>
    listField(_terminalsField, holders);

List<int> diagramRecords(
  List<List<int>> objects, {
  List<List<int>> signals = const [],
  (int, int, int, int) bounds = (0, 0, 400, 400),
}) => objectNode(_rootTag, _rootClass, 1, [
  ...objectNode(_frameField, _frameClass, _frameOid, [
    ...listField(_objectsField, objects),
    ...listField(_signalsField, signals),
  ]),
  ...boundsField(bounds.$1, bounds.$2, bounds.$3, bounds.$4),
  ...rootBounds(),
]);

List<int> terminalHolder(int oid, int part, int flags, int top, int left) =>
    element(_terminalHolder, oid, [
      if (flags != 0) ...numberField(_objFlags, flags),
      ...objectNode(_dcoRef, _primitiveTerminal, part, [
        ...rectField(
          _termBounds,
          top,
          left,
          top + _terminalSize,
          left + _terminalSize,
        ),
      ]),
    ]);

List<int> signal(
  int oid,
  List<int> ends, {
  List<int>? route,
  int? kind = signalDouble,
}) => element(_signal, oid, [
  ...listField(_terminalsField, [
    for (final e in ends) referenceNode(_elementTag, e),
  ]),
  if (route != null) ...leaf(_wireTable, route),
  if (kind != null) ...numberField(_lastSignalKind, kind),
]);

const int _panelRootClass = 0x4c;
const int _paneField = 0x0db;
const int _savedSizeField = 0x275;
const int _paneClass = 0x11c;
const int _subViCallClass = 0x31;
const int _panelRootOid = 0x7e00;
const int _savedBy = 4;
const int _savedRecordLength = 96;
const List<int> _version12 = [0x12, 0x00, 0x80, 0x00, 0, 0];

Uint8List demoViImage({String name = 'demo.vi'}) => rsrcImage([
  FixtureSection('LVSR', Uint8List(_savedRecordLength), name: name),
  FixtureSection('vers', [..._version12, ...pascal('12.0'), 0], id: _savedBy),
  FixtureSection(
    'FPHb',
    heapBody(
      objectNode(_rootTag, _rootClass, _panelRootOid, [
        ...objectNode(_frameField, _panelRootClass, _panelRootOid + 1, [
          ...boundsField(0, 0, 300, 400),
          ...listField(_memberListField, []),
          ...objectNode(_paneField, _paneClass, _panelRootOid + 2, [
            ...boundsField(0, 0, 300, 400),
            ...rectField(_docBoundsField, 0, 0, 0, 0),
            ...listField(_objectsField, [
              labelNode(_elementTag, _panelRootOid + 3, 'Labwright demo', (
                20,
                20,
                37,
                120,
              )),
            ]),
            ...cosmImage(),
          ]),
          ...rectField(_savedSizeField, 0, 0, 300, 400),
        ]),
        ...rootBounds(),
      ]),
    ),
  ),
  FixtureSection(
    'BDHb',
    heapBody(
      diagramRecords([
        whileLoop(
          2,
          (10, 10, 160, 260),
          structColor: 0x7F7F7F,
          objects: [
            element(_subViCallClass, 3, [
              ...labelField(4, 'Acquire.vi', (-17, 0, 0, 60)),
              ...boundsField(60, 80, 92, 112),
            ]),
          ],
        ),
      ]),
    ),
  ),
]);

const int _tunnelsField = 0x137;
const int _shiftRegistersField = 0x112;
const int _tunnelConditionsField = 0x282;

const int _framesField = 0x05e;
const int _structColorField = 0x119;

List<int> frameElement(int oid, List<List<int>> objects) => element(
  _frameClass,
  oid,
  [...listField(_objectsField, objects), ...listField(_signalsField, const [])],
);

List<int> whileLoop(
  int oid,
  (int, int, int, int) rect, {
  List<List<int>> objects = const [],
  int? structColor,
}) => element(0x21, oid, [
  ...terminalsField(const []),
  ...boundsField(rect.$1, rect.$2, rect.$3, rect.$4),
  ...listField(_tunnelsField, const []),
  ...listField(_framesField, [frameElement(oid + 0x7000, objects)]),
  if (structColor != null) ...colorField(_structColorField, structColor),
  ...listField(_shiftRegistersField, const []),
  ...listField(_tunnelConditionsField, const []),
]);

List<int> colorField(int id, int rgb) =>
    leaf(id, [for (var k = 3; k >= 0; k--) (rgb >> (8 * k)) & _byteMask]);

typedef TestWireEnd = ({int oid, Rect? anchor, Rect? meets, Offset heading});

List<TestWireEnd> wireEnds(lw.LwObject wire) {
  final ends = wire.wire!.ends;
  return [
    for (final t in wire.wire!.terminals)
      if (t != null)
        (
          oid: t.oid,
          anchor: sceneAnchor(t),
          meets: switch (t.terminalHolder?.area) {
            final a? when a.left != a.right || a.top != a.bottom => sceneRect(
              a,
            ),
            _ => null,
          },
          heading: switch (ends.where((e) => e.terminal == t).lastOrNull) {
            final e? => Offset(
              e.heading.left
                  ? -1
                  : e.heading.right
                  ? 1
                  : 0,
              e.heading.up
                  ? -1
                  : e.heading.down
                  ? 1
                  : 0,
            ),
            null => Offset.zero,
          },
        ),
  ];
}

typedef TestSegment = ({Offset from, Offset to});

List<TestSegment> wireSegments(lw.LwObject wire) => [
  for (final g in wire.wire!.segments)
    (from: scenePoint(g.from), to: scenePoint(g.to)),
];
