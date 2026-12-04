import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';

const List<int> _pngSignature = [
  0x89,
  0x50,
  0x4e,
  0x47,
  0x0d,
  0x0a,
  0x1a,
  0x0a,
];

bool looksLikePng(Uint8List bytes) {
  if (bytes.length < _pngSignature.length) return false;
  for (var i = 0; i < _pngSignature.length; i++) {
    if (bytes[i] != _pngSignature[i]) return false;
  }
  return true;
}

String? viFileName(RsrcDocument doc) {
  for (var s = 0; s < doc.sections.length; s++) {
    if (doc.sections.nameOrder(s) == 0) return doc.text(doc.sections.name(s));
  }
  return null;
}

enum GapTag {
  title('TITL'),
  owningLibraries('LIBN');

  const GapTag(this.text);
  final String text;
  int get word => fourccOf(text);
}

List<String> _textBlockTexts(RsrcDocument doc, GapTag tag) {
  final blocks = doc.textBlocks;
  for (var b = 0; b < blocks.length; b++) {
    if (doc.sections.tag(blocks.section(b)) != tag.word) continue;
    return [
      if (!blocks.text(b).isEmpty) doc.text(blocks.text(b)),
      for (
        var t = blocks.textsFirst(b);
        t < blocks.textsFirst(b) + blocks.textsCount(b);
        t++
      )
        doc.text(doc.texts.text(t)),
    ];
  }
  return const [];
}

String? windowTitle(RsrcDocument doc) =>
    _textBlockTexts(doc, GapTag.title).firstOrNull;

List<String> owningLibraryNames(RsrcDocument doc) =>
    _textBlockTexts(doc, GapTag.owningLibraries);

const int _majorShift = 24;
const int _minorShift = 20;
const int _patchShift = 16;
const int _byteMask = 0xff;
const int _nibbleMask = 0xf;
const int _bcdBase = 16;
const int _decimalBase = 10;

String versionWordText(int word) {
  final bcd = word >> _majorShift & _byteMask;
  final major = bcd ~/ _bcdBase * _decimalBase + bcd % _bcdBase;
  final minor = word >> _minorShift & _nibbleMask;
  final patch = word >> _patchShift & _nibbleMask;
  return patch == 0 ? '$major.$minor' : '$major.$minor.$patch';
}

String? savingVersionText(RsrcDocument doc) => doc.saveRecords.length == 0
    ? null
    : versionWordText(doc.saveRecords.version(0));

int undecodedBytes(RsrcDocument doc, LwTable? table, int row) {
  if (table == null || table == LwTable.files) return 0;
  final rows = doc.rowsOf(table);
  if (row >= rows.length) return 0;
  var sum = 0;
  for (final (f, field) in lwDescribeTable(table).fields.indexed) {
    switch (field.type) {
      case LwFieldType.undecoded:
        sum += LwSpan(rows.field(row, f) as int).len;
      case LwFieldType.rows:
        final (first, count) = rows.field(row, f) as (int, int);
        for (var k = 0; k < count; k++) {
          sum += undecodedBytes(doc, field.refers, first + k);
        }
      default:
    }
  }
  return sum;
}

typedef TagCoverage = ({
  String tag,
  int sections,
  int opaque,
  int bytes,
  int undecoded,
});

List<TagCoverage> tagCoverage(RsrcDocument doc) {
  final byTag = <int, TagCoverage>{};
  final sections = doc.sections;
  for (var s = 0; s < sections.length; s++) {
    final table = sections.bodyTable(s);
    if (table == LwTable.files) continue;
    final tag = sections.tag(s);
    final before =
        byTag[tag] ??
        (tag: fourccText(tag), sections: 0, opaque: 0, bytes: 0, undecoded: 0);
    byTag[tag] = (
      tag: before.tag,
      sections: before.sections + 1,
      opaque: before.opaque + (table == LwTable.opaques ? 1 : 0),
      bytes: before.bytes + doc.bodyLength(s),
      undecoded:
          before.undecoded + undecodedBytes(doc, table, sections.body(s)),
    );
  }
  return byTag.values.toList()..sort((a, b) => b.bytes.compareTo(a.bytes));
}

const int _iconSide = 32;
const int _bitsPerByte = 8;

Uint8List iconIndices(RsrcDocument doc, int icon) {
  final bits = doc.icons.bits(icon);
  final packed = doc.bytes(doc.icons.pixels(icon));
  final out = Uint8List(_iconSide * _iconSide);
  final perByte = _bitsPerByte ~/ bits;
  final mask = (1 << bits) - 1;
  for (var p = 0; p < out.length && p ~/ perByte < packed.length; p++) {
    final shift = _bitsPerByte - bits * (p % perByte + 1);
    out[p] = packed[p ~/ perByte] >> shift & mask;
  }
  return out;
}

enum PanelClass {
  chrome(9),
  label(10),
  controlPart(11),
  terminalCluster(12),
  itemList(13),
  numericDisplay(224);

  const PanelClass(this.code);
  final int code;
}

const int _implausibleExtent = 8000;

bool isPanelLabel(RsrcDocument doc, int object) =>
    doc.objects.heap(object) == LwHeapKind.panel.value &&
    doc.objects.classCode(object) == PanelClass.label.code;

List<int> panelDrawables(RsrcDocument doc, List<int> panel) {
  final objects = doc.objects;
  bool underControl(int object) {
    for (var p = objects.parent(object); p != lwNone; p = objects.parent(p)) {
      if (objects.role(p) == LwClassRole.control.value) return true;
    }
    return false;
  }

  bool scaffolding(int object) => switch (objects.classCode(object)) {
    final code when code == PanelClass.chrome.code => true,
    final code
        when code == PanelClass.numericDisplay.code ||
            code == PanelClass.controlPart.code ||
            code == PanelClass.terminalCluster.code ||
            code == PanelClass.itemList.code =>
      underControl(object),
    _ => false,
  };
  final drawable = [
    for (final o in panel)
      if (objects.hasBounds(o) != 0)
        if (objects.right(o) - objects.left(o) case final w
            when w > 0 && w < _implausibleExtent)
          if (objects.bottom(o) - objects.top(o) case final h
              when h > 0 && h < _implausibleExtent)
            if (objects.role(o) != LwClassRole.root.value &&
                !(isPanelLabel(doc, o) &&
                    objects.left(o) == 0 &&
                    objects.bottom(o) == 0) &&
                !scaffolding(o))
              o,
  ];
  return drawable..sort((a, b) {
    final byDepth = objects.depth(a).compareTo(objects.depth(b));
    return byDepth != 0 ? byDepth : a.compareTo(b);
  });
}
