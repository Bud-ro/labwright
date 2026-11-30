library;

import 'dart:typed_data';

import '../doc/vi_doc.dart';
import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import 'heap.dart';

sealed class HeapSpanValue {
  const HeapSpanValue();
}

final class HeapRectValue extends HeapSpanValue {
  const HeapRectValue(this.rect);
  final HeapRect rect;
}

final class HeapTextValue extends HeapSpanValue {
  const HeapTextValue(this.text);
  final String text;
}

final class HeapColorValue extends HeapSpanValue {
  const HeapColorValue(this.rgb);
  final int? rgb;
}

final class HeapNumberValue extends HeapSpanValue {
  const HeapNumberValue(this.value, {this.ascii});
  final int value;
  final String? ascii;
}

final class HeapDoubleValue extends HeapSpanValue {
  const HeapDoubleValue(this.value);
  final double value;
}

const int _rgbMask = 0xffffff;
const int _transparentFlag = 0x01;
const int _colorFlagShift = 24;
const int _groupLeadStep = 0x08;
const int _byteMask = 0xff;
const int _byteBits = 8;

String _hex2(int value) => value.toRadixString(16).padLeft(2, '0');

final class HeapSpans {
  HeapSpans._(this._doc, this.heap, {required bool owned}) : _owned = owned;
  static HeapSpans? of(ViSection section) {
    final doc = section.doc.framed();
    final owned = !identical(doc, section.doc);
    final heap = doc.heapOf(section);
    if (heap != null) return HeapSpans._(doc, heap, owned: owned);
    if (owned) doc.dispose();
    return null;
  }

  static HeapSpans? ofBody(String tag, Uint8List body) {
    final doc = ViSection.loose(tag, body, spans: true).doc;
    if (doc.tables.heap.length != 0) return HeapSpans._(doc, 0, owned: true);
    doc.dispose();
    return null;
  }

  final ViDoc _doc;
  final bool _owned;
  void dispose() {
    if (_owned) _doc.dispose();
  }

  DocTables get tables => _doc.tables;
  final int heap;
  bool get isFrontPanel => tables.heap.kind[heap] == HeapKind.frontPanel.index;
  int get firstRow => tables.heap.spansFirst[heap];
  int get length => tables.heap.spansCount[heap];
  int get framedEnd => tables.heap.framedEnd[heap];
  late final Uint8List body = () {
    final section = tables.heap.section[heap];
    final at = tables.section.bodyAt[section];
    final arena = tables.section.compressed[section] != 0 ? tables.inflated : tables.file;
    return Uint8List.sublistView(arena, at, at + tables.section.bodyLen[section]);
  }();
  HeapSpanInfo operator [](int index) => HeapSpanInfo._(this, firstRow + index);
  Iterable<HeapSpanInfo> get all sync* {
    for (var index = 0; index < length; index++) {
      yield this[index];
    }
  }

  int indexAt(int offset) {
    final at = tables.span.bytesAt;
    var low = 0, high = length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (at[firstRow + mid] < offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  int? _textRow(int row) {
    final owners = tables.spanText.span;
    var low = 0, high = owners.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (owners[mid] < row) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < owners.length && owners[low] == row ? low : null;
  }
}

final class HeapSpanInfo {
  HeapSpanInfo._(this.spans, this.row);
  final HeapSpans spans;
  final int row;
  SpanTable get _span => spans.tables.span;
  int get offset => _span.bytesAt[row];
  int get length => _span.bytesLen[row];
  int get lead => spans.body[offset];
  HeapSpanKind get kind => HeapSpanKind.of(_span.kind[row]);
  HeapValueWidth get width => HeapValueWidth.of(_span.width[row]);
  HeapDecodeTier get tier => HeapDecodeTier.of(_span.tier[row]);
  int get id => _span.id[row];
  int get number => _span.value[row];
  int get objectRow => _span.object[row];
  int get headerLength => _span.headerLen[row];
  Uint8List get payload => Uint8List.sublistView(spans.body, offset + headerLength, offset + length);
  String? get text {
    final at = spans._textRow(row);
    if (at == null) return null;
    final texts = spans.tables.spanText;
    return String.fromCharCodes(spans.tables.spanStrings, texts.textAt[at], texts.textAt[at] + texts.textLen[at]);
  }

  HeapRect? get rect => width == HeapValueWidth.rect ? HeapRect.fromPayload(payload) : null;
  double? get float => width == HeapValueWidth.f64 ? ByteData.sublistView(payload).getFloat64(0) : null;
  bool get isScalar => switch (width) {
    HeapValueWidth.u8 || HeapValueWidth.u16 || HeapValueWidth.u24 || HeapValueWidth.u32 || HeapValueWidth.flag => true,
    HeapValueWidth.none ||
    HeapValueWidth.f64 ||
    HeapValueWidth.text ||
    HeapValueWidth.rect ||
    HeapValueWidth.counted => false,
  };
  HeapAttribute get attribute => HeapAttribute.fromRaw(id);
  HeapOpcode get opcode => HeapOpcode.fromByte(id);
  HeapPropertyToken get _token => HeapPropertyToken.lookup(id >> _byteBits, id & _byteMask)!;
  HeapAttrKind get attrKind => switch (width) {
    HeapValueWidth.f64 => HeapAttrKind.controlParam,
    HeapValueWidth.text => HeapAttrKind.stringBlob,
    HeapValueWidth.rect => HeapAttrKind.rectangle,
    HeapValueWidth.counted => HeapAttrKind.container,
    _ => attribute.kind,
  };
  int get rgb => number & _rgbMask;
  bool get isTransparent => rgb == 0 && number >>> _colorFlagShift == _transparentFlag;
  String get title => switch (kind) {
    HeapSpanKind.objectOpen =>
      'Object · ${spans.isFrontPanel ? FpObjectClass.fromCode(id).label : BdObjectClass.fromCode(id).label}',
    HeapSpanKind.reference => '${HeapRefKind.fromRaw(id).refName} → #$number',
    HeapSpanKind.property => '${_hex2(lead)} ${_hex2(id & _byteMask)} · ${_token.tokenName}',
    HeapSpanKind.groupOpen => 'Group open · tag 0x${_hex2(id)}',
    HeapSpanKind.groupClose => 'Group close · tag 0x${_hex2(id)}',
    HeapSpanKind.record => 'C4 ${_hex2(id)} · ${opcode == HeapOpcode.unknown ? 'record' : opcode.name}',
    HeapSpanKind.attribute =>
      '${_hex2(lead)} · ${attribute == HeapAttribute.unknown ? 'attribute 0x${(id & _byteMask).toRadixString(16)}' : attribute.attrName}',
    HeapSpanKind.other => 'lead 0x${lead.toRadixString(16)}',
  };
  String get detail => switch (kind) {
    HeapSpanKind.objectOpen => 'Declares object #$number of class 0x${id.toRadixString(16)}.',
    HeapSpanKind.reference => 'A typed reference to another object.',
    HeapSpanKind.property => 'Object property.',
    HeapSpanKind.groupOpen =>
      'Opens a bracket-tree group; the type tag at +3 distinguishes it from a property token. '
          'Its close carries lead 0x${_hex2(lead - _groupLeadStep)} and the same tag.',
    HeapSpanKind.groupClose => 'Closes the group opened with lead 0x${_hex2(lead + _groupLeadStep)} and the same tag.',
    HeapSpanKind.record => switch (width) {
      HeapValueWidth.rect => 'Rectangle (4× s16).',
      HeapValueWidth.text => 'String payload.',
      _ =>
        opcode.isDecoded
            ? 'A decoded ${opcode.name} record.'
            : 'A framed record with a ${length - headerLength}-byte payload.',
    },
    HeapSpanKind.attribute => switch (attrKind) {
      HeapAttrKind.color => 'Colour.',
      HeapAttrKind.controlParam => 'Numeric-control parameter (f64).',
      HeapAttrKind.stringBlob => 'String/blob.',
      HeapAttrKind.rectangle => 'Rectangle (4× s16).',
      HeapAttrKind.container => 'A length-prefixed container whose lead byte counts its entries.',
      final other => '${other.name} attribute (${width.name}).',
    },
    HeapSpanKind.other => 'A framed record of no decoded family.',
  };
  String? get confidence => switch (kind) {
    HeapSpanKind.objectOpen => _unlessConfirmed(
      spans.isFrontPanel ? FpObjectClass.fromCode(id).confidence : BdObjectClass.fromCode(id).confidence,
      ClassConfidence.confirmed,
    ),
    HeapSpanKind.reference => _unlessConfirmed(HeapRefKind.fromRaw(id).confidence, AttrConfidence.confirmed),
    HeapSpanKind.property => _unlessConfirmed(_token.confidence, AttrConfidence.confirmed),
    _ => null,
  };
  HeapSpanValue? get value => switch (kind) {
    HeapSpanKind.objectOpen || HeapSpanKind.reference => HeapNumberValue(number),
    HeapSpanKind.property => width == HeapValueWidth.none ? null : HeapNumberValue(number),
    HeapSpanKind.groupOpen || HeapSpanKind.groupClose || HeapSpanKind.other => null,
    HeapSpanKind.record => switch (width) {
      HeapValueWidth.rect => HeapRectValue(rect!),
      HeapValueWidth.text => HeapTextValue(text!),
      _ => null,
    },
    HeapSpanKind.attribute => switch (attrKind) {
      HeapAttrKind.color => HeapColorValue(isTransparent ? null : rgb),
      HeapAttrKind.controlParam => HeapDoubleValue(float ?? 0),
      HeapAttrKind.stringBlob => HeapTextValue(width == HeapValueWidth.text ? text! : ''),
      HeapAttrKind.rectangle => width == HeapValueWidth.rect ? HeapRectValue(rect!) : null,
      HeapAttrKind.container => HeapNumberValue(number),
      _ => HeapNumberValue(number, ascii: text),
    },
  };
}

String? _unlessConfirmed<T extends Enum>(T confidence, T confirmed) => confidence == confirmed ? null : confidence.name;
