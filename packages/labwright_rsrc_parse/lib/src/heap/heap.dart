/// The C4 record heap: the body of an `FPHb`/`BDHb` section after its length word, read as a
/// stream of records that [recordSkip] sizes by their lead byte.
///
/// ```text
/// offset  size  field    meaning
/// 0       4     length   u32; the walk starts at 4
/// 4       rest  records  one record per lead byte, sized as below
/// ```
///
/// Record forms, as [recordSkip], [heapObjectHeaderAt], [decodeHeapAttr], [decodeHeapRef] and
/// [decodeHeapPropertyToken] read them:
///
/// ```text
/// lead            layout                                              read by
/// 10 11 12        [lead][tag][02][fe][u16 kind][fd][u16 oid]          heapObjectHeaderAt: object open, 9 bytes;
///                 [lead][tag][02][fe][u16 kind][fd][80 00][u32 oid]   13 bytes when byte 7 has bit 0x80 set
/// 10..13          [lead][groupTag][count][typeTag] items              group open when byte 3 is a type tag
///                                                                     (fb: 2-byte items; fe, fd: 3-byte items, 7 when
///                                                                     an item starts fd with bit 0x80 set)
/// 08..0b          [lead][tag]                                         group close, 2 bytes
/// 0x..1x          [lead][tag]                                         2 bytes unless byte 3 is a type tag (typed list)
/// c4              [c4][opcode][len]                  [payload]        C4 record; len ff escapes to [ff][u16 len];
///                                                                     opcode named by HeapOpcode, payload by HeapShape
/// c5 c6           [lead][id][len][payload]                            counted attribute; c6 with len ff escapes to
///                                                                     [ff][u16 len]; HeapAttribute.raw = (lead & 3) << 8 | id;
///                                                                     payload 8 bytes = rect, f64 for the scale ids,
///                                                                     length-prefixed string for the string ids,
///                                                                     otherwise a container whose first byte is the value
/// x4 x5 x6        [lead][id][value]                                   attribute whose high nibble sizes the value:
///                                                                     0 = flag false, 2 = u8, 4 = u16, 6 = u24, 8 = u32
///                                                                     (rgb), e = flag true
/// 14..17          [lead][id][01][fd][u16 oid]                         reference, 6 bytes; [fd][80 00][u32 oid] = 10;
///                                                                     HeapRefKind.raw = (lead & 3) << 8 | id
/// op subop        [op][subop] ([count][typeTag] items)                property token named by HeapPropertyToken;
///                                                                     the selector form is the 2 bytes alone
/// 04              [04][x]                                             type descriptor token, 2 bytes
/// 02 fe           [02][fe] + 5 bytes                                  7 bytes; content not decoded
/// ```
///
/// [walkHeapBody] frames the body into [HeapSpan]s; [walkHeapObjects] replays it as an object
/// tree; [scanC4Records] collects the C4 records; [measureHeapTiers] grades every span by
/// [HeapDecodeTier].
library;

import 'dart:typed_data';

import '../decode.dart';
import '../doc/vi_doc.dart';
import '../generated/catalogue.dart';

export '../generated/catalogue.dart'
    show
        AttrConfidence,
        HeapAttrKind,
        HeapAttribute,
        HeapOpcode,
        HeapPropertyToken,
        HeapRefKind,
        HeapShape,
        PropTokenForm;

/// Lead byte of a C4 record.
const int kHeapRecordPrefix = 0xc4;

/// Bytes of the shortest object header, the u16 oid form.
const int kHeapObjectHeaderMinLength = 9;

/// Whether [lead] can open an object, `0x10`–`0x12`.
bool isHeapObjectHeaderLead(int lead) => lead >= 0x10 && lead <= 0x12;

/// Whether [lead] can open a group, `0x10`–`0x13`.
bool isHeapGroupOpenLead(int lead) => lead >= 0x10 && lead <= 0x13;

/// Whether [lead] closes a group, `0x08`–`0x0b`.
bool isHeapGroupCloseLead(int lead) => lead >= 0x08 && lead <= 0x0b;

/// The full id of an attribute or reference record, `(lead & 3) << 8 | id`.
int heapRawId(int lead, int id) => ((lead & 3) << 8) | id;

/// Size of the [heapRawId] space, ten bits.
const int kHeapRawIdCount = 0x400;

/// Whether [tagByte] is one of the typed-list tags `fb`, `fe`, `fd`.
bool isHeapTypeTag(int tagByte) => tagByte == 0xfb || tagByte == 0xfe || tagByte == 0xfd;

/// How an attribute value is stored.
enum HeapAttrWidth {
  /// One value byte.
  u8,

  /// Two value bytes.
  u16,

  /// Three value bytes.
  u24,

  /// Four value bytes.
  rgb,

  /// No value bytes; the high nibble carries true or false.
  flag,

  /// An 8-byte float payload.
  f64,

  /// A length-prefixed payload read as a string.
  blob,

  /// An 8-byte rectangle payload.
  rect,

  /// A counted payload of nested records.
  container,
}

/// One decoded attribute record.
class HeapAttr {
  const HeapAttr({
    required this.attribute,
    required this.id,
    required this.rawTag,
    required this.width,
    required this.value,
    required this.length,
    this.rawValueBytes,
  });

  final HeapAttribute attribute;

  /// The low byte of the attribute id.
  final int id;

  /// The full attribute id, `(lead & 3) << 8 | id`.
  final int rawTag;

  final HeapAttrWidth width;

  final Object value;

  /// Bytes the record occupies, header included.
  final int length;

  /// The payload bytes of a counted attribute; null for the nibble-sized forms.
  final Uint8List? rawValueBytes;

  HeapAttrKind get kind => switch (width) {
    HeapAttrWidth.f64 => HeapAttrKind.controlParam,
    HeapAttrWidth.blob => HeapAttrKind.stringBlob,
    HeapAttrWidth.rect => HeapAttrKind.rectangle,
    HeapAttrWidth.container => HeapAttrKind.container,
    _ => attribute.kind,
  };

  int? get asInt => switch (value) {
    final int number => number,
    _ => null,
  };

  double? get asDouble => switch (value) {
    final double number => number,
    _ => null,
  };

  String? get asString => switch (value) {
    final String text => text,
    _ => null,
  };

  String? get asciiText => switch (value) {
    final int number when _isAsciiIntRaw[rawTag] => _asciiFromInt(number),
    _ => null,
  };

  HeapRect? get asRect => switch (value) {
    final HeapRect rect => rect,
    _ => null,
  };

  ({int a, int b})? get asPoint => switch (value) {
    final int number when kind == HeapAttrKind.point && width == HeapAttrWidth.rgb => (
      a: (number >> 16).toSigned(16),
      b: (number & 0xffff).toSigned(16),
    ),
    _ => null,
  };

  int? get rgb => switch (value) {
    final int number when kind == HeapAttrKind.color => number & 0xffffff,
    _ => null,
  };

  bool get isTransparent => switch (value) {
    final int number => rgb == 0 && number >>> 24 == 0x01,
    _ => false,
  };
}

List<bool> _rawTable(Set<int> raws) => [for (var raw = 0; raw < kHeapRawIdCount; raw++) raws.contains(raw)];

const Set<int> _rectPayloadRaws = {0x129, 0x163, 0x164, 0x275};

final List<bool> _isRectPayloadRaw = _rawTable(_rectPayloadRaws);

const Set<int> _f64PayloadRaws = {0x1f5, 0x1f6, 0x1f7, 0x1f8, 0x1f9, 0x1fa, 0x220, 0x221, 0x222};

final List<bool> _isF64PayloadRaw = _rawTable(_f64PayloadRaws);

const Set<int> _inlineStringRaws = {0x231};

final List<bool> _isInlineStringRaw = _rawTable(_inlineStringRaws);

const Set<int> _u32StringRaws = {0x26c};

final List<bool> _isU32StringRaw = _rawTable(_u32StringRaws);

const Set<int> _asciiIntRaws = {0x022, 0x0c4};

final List<bool> _isAsciiIntRaw = _rawTable(_asciiIntRaws);

bool _isPrintableAscii(int byte) => byte >= 0x20 && byte < 0x7f;

String? _asciiFromInt(int v) {
  if (v <= 0) return null;
  final chars = <int>[];
  for (var x = v; x > 0; x >>= 8) {
    final b = x & 0xff;
    if (!_isPrintableAscii(b)) return null;
    chars.add(b);
  }
  return String.fromCharCodes(chars.reversed);
}

/// Value bytes an inline attribute's high nibble declares; null for a nibble that is not one.
int? _attrNibbleValueBytes(int nibble) => switch (nibble) {
  0x0 || 0xe => 0,
  0x2 => 1,
  0x4 => 2,
  0x6 => 3,
  0x8 => 4,
  _ => null,
};

/// The attribute record at [offset], or null when the bytes there are not one.
HeapAttr? decodeHeapAttr(Uint8List body, int offset) {
  if (offset + 2 > body.length) return null;
  final view = ByteData.sublistView(body);
  final op = body[offset];
  final id = body[offset + 1];
  final raw = heapRawId(op, id);

  if (op == 0xc6 && offset + 3 <= body.length && _isInlineStringRaw[raw] && body[offset + 2] != 0xff) {
    final len = body[offset + 2];
    if (offset + 3 + len <= body.length) {
      final text = String.fromCharCodes(body.sublist(offset + 3, offset + 3 + len).where(_isPrintableAscii));
      return HeapAttr(
        attribute: HeapAttribute.fromRaw(raw),
        id: id,
        rawTag: raw,
        width: HeapAttrWidth.blob,
        value: text,
        length: 3 + len,
        rawValueBytes: Uint8List.sublistView(body, offset + 3, offset + 3 + len),
      );
    }
  }

  if ((op == 0xc5 || op == 0xc6) && offset + 11 <= body.length && body[offset + 2] == 0x08) {
    if (_isRectPayloadRaw[raw]) {
      return HeapAttr(
        attribute: HeapAttribute.fromRaw(raw),
        id: id,
        rawTag: raw,
        width: HeapAttrWidth.rect,
        value: HeapRect(
          top: view.getInt16(offset + 3),
          left: view.getInt16(offset + 5),
          bottom: view.getInt16(offset + 7),
          right: view.getInt16(offset + 9),
        ),
        length: 11,
      );
    }
    if (_isF64PayloadRaw[raw]) {
      final value = view.getFloat64(offset + 3);
      return HeapAttr(
        attribute: HeapAttribute.fromRaw(raw),
        id: id,
        rawTag: raw,
        width: HeapAttrWidth.f64,
        value: value,
        length: 11,
        rawValueBytes: Uint8List.sublistView(body, offset + 3, offset + 11),
      );
    }
  }

  if (op == 0xc6 && offset + 5 <= body.length && body[offset + 2] == 0xff) {
    final len = view.getUint16(offset + 3);
    final end = offset + 5 + len;
    if (end <= body.length && len >= 4) {
      final strLen = view.getUint32(offset + 5);
      final from = offset + 9, to = (from + strLen) <= end ? from + strLen : end;
      final bytes = body.sublist(from, to);
      final chars = bytes.where(_isPrintableAscii).toList();
      if (bytes.isNotEmpty && chars.length / bytes.length >= 0.9) {
        return HeapAttr(
          attribute: HeapAttribute.fromRaw(raw),
          id: id,
          rawTag: raw,
          width: HeapAttrWidth.blob,
          value: String.fromCharCodes(chars),
          length: 5 + len,
          rawValueBytes: Uint8List.sublistView(body, offset + 5, offset + 5 + len),
        );
      }
    }
  }

  if (op == 0xc6 && offset + 3 <= body.length && _isU32StringRaw[raw]) {
    final len = body[offset + 2];
    if (len != 0xff && len != 0x08 && len >= 5 && offset + 3 + len <= body.length) {
      final payloadStart = offset + 3;
      final strLen = view.getUint32(payloadStart);
      final slack = len - (strLen + 4);
      if (strLen >= 1 && slack >= 0 && !(strLen <= 2 && slack >= 8)) {
        final bytes = body.sublist(payloadStart + 4, payloadStart + 4 + strLen);
        if (bytes.every(_isPrintableAscii)) {
          return HeapAttr(
            attribute: HeapAttribute.fromRaw(raw),
            id: id,
            rawTag: raw,
            width: HeapAttrWidth.blob,
            value: String.fromCharCodes(bytes),
            length: 3 + len,
            rawValueBytes: Uint8List.sublistView(body, offset + 3, offset + 3 + len),
          );
        }
      }
    }
  }

  if (op == 0xc5 || op == 0xc6) {
    if (offset + 3 > body.length) return null;
    var headerLen = 3;
    var len = body[offset + 2];
    if (op == 0xc6 && len == 0xff) {
      if (offset + 5 > body.length) return null;
      headerLen = 5;
      len = view.getUint16(offset + 3);
    }
    if (offset + headerLen + len > body.length) return null;
    return HeapAttr(
      attribute: HeapAttribute.fromRaw(raw),
      id: id,
      rawTag: raw,
      width: HeapAttrWidth.container,
      value: len > 0 ? body[offset + headerLen] : 0,
      length: headerLen + len,
      rawValueBytes: Uint8List.sublistView(body, offset + headerLen, offset + headerLen + len),
    );
  }

  final lo = op & 0xf, hi = op >> 4;
  if (lo == 4 || lo == 5 || lo == 6) {
    final valueBytes = _attrNibbleValueBytes(hi);
    if (valueBytes == null) return null;
    if (hi == 0x0 && op != 0x04 && offset + 4 <= body.length && isHeapTypeTag(body[offset + 3])) {
      return null;
    }
    final valEnd = offset + 2 + valueBytes;
    if (valEnd > body.length) return null;
    HeapAttrWidth width;
    Object value;
    switch (hi) {
      case 0x0:
        width = HeapAttrWidth.flag;
        value = 0;
      case 0x2:
        width = HeapAttrWidth.u8;
        value = body[offset + 2];
      case 0x4:
        width = HeapAttrWidth.u16;
        value = view.getUint16(offset + 2);
      case 0x6:
        width = HeapAttrWidth.u24;
        value = (view.getUint16(offset + 2) << 8) | body[offset + 4];
      case 0x8:
        width = HeapAttrWidth.rgb;
        value = view.getUint32(offset + 2);
      default:
        width = HeapAttrWidth.flag;
        value = 1;
    }
    return HeapAttr(
      attribute: HeapAttribute.fromRaw(raw),
      id: id,
      rawTag: raw,
      width: width,
      value: value,
      length: 2 + valueBytes,
    );
  }

  return null;
}

/// One C4 record: its opcode and payload at [offset] within the section.
class HeapRecord {
  const HeapRecord({
    required this.sectionTag,
    required this.offset,
    required this.opcode,
    required this.payload,
    this.headerLength = 3,
  });

  final String sectionTag;

  final int offset;

  /// 3, or 5 when the length byte escaped to `ff` and a u16.
  final int headerLength;

  final int opcode;

  final Uint8List payload;

  HeapOpcode get kind => HeapOpcode.fromByte(opcode);

  int get byteLength => headerLength + payload.length;

  HeapRect? get rect => kind.shape == HeapShape.rectangle ? HeapRect.fromPayload(payload) : null;

  HeapRect? get bounds => kind == HeapOpcode.bounds ? HeapRect.fromPayload(payload) : null;

  HeapRect? get sizeRect => kind == HeapOpcode.size ? HeapRect.fromPayload(payload) : null;

  String? get text => kind.shape == HeapShape.string ? heapRecordText(payload) : null;

  Uint8List? get rawText => kind.shape == HeapShape.string && payload.isNotEmpty ? payload : null;

  String? get descriptionText => kind == HeapOpcode.description ? heapDescriptionText(payload) : null;

  String? get path => kind == HeapOpcode.path ? heapRecordPath(payload) : null;

  Uint8List? get rawPathBytes => kind == HeapOpcode.path && payload.isNotEmpty ? payload : null;

  List<HeapRecord> get children =>
      kind.shape == HeapShape.container ? scanC4Records(payload, sectionTag) : const <HeapRecord>[];
}

/// A C4 record of [opcode] over [payload]: the prefix, the opcode, then the length as one byte,
/// or `ff` and a `u16` from 255 bytes.
Uint8List encodeHeapC4Record(int opcode, List<int> payload) {
  final wide = payload.length >= 0xff;
  final out = Uint8List((wide ? 5 : 3) + payload.length);
  out[0] = kHeapRecordPrefix;
  out[1] = opcode;
  if (wide) {
    out[2] = 0xff;
    ByteData.sublistView(out).setUint16(3, payload.length);
  } else {
    out[2] = payload.length;
  }
  out.setAll(wide ? 5 : 3, payload);
  return out;
}

/// A string-shaped record's text, with line ends normalised; null when a byte is not text.
String? heapRecordText(Uint8List payload) {
  if (payload.isEmpty) return null;
  var hasReturn = false;
  for (final b in payload) {
    if (b == 0x0d) {
      hasReturn = true;
    } else if ((b < 32 && b != 0x09 && b != 0x0a) || b >= 127) {
      return null;
    }
  }
  final text = String.fromCharCodes(payload);
  return hasReturn ? text.replaceAll('\r\n', '\n').replaceAll('\r', '\n') : text;
}

bool _isDescriptionTextByte(int byte) => (byte >= 32 && byte < 127) || byte == 9 || byte == 10 || byte == 13;

/// A description record's text: the printable bytes when nine in ten are, else its text runs
/// of six bytes or more joined by newlines; null when it has neither.
String? heapDescriptionText(Uint8List payload) {
  if (payload.isNotEmpty) {
    var printable = 0;
    for (final byte in payload) {
      if (_isDescriptionTextByte(byte)) printable++;
    }
    if (printable == payload.length) return String.fromCharCodes(payload).trim();
    if (printable / payload.length >= 0.9) {
      return String.fromCharCodes(payload.where(_isDescriptionTextByte)).trim();
    }
  }

  final runs = <String>[];
  var i = 0;
  while (i < payload.length) {
    final len = payload[i];
    if (len >= 6 &&
        i + 1 + len <= payload.length &&
        payload.sublist(i + 1, i + 1 + len).every(_isDescriptionTextByte)) {
      runs.add(String.fromCharCodes(payload.sublist(i + 1, i + 1 + len)));
      i += 1 + len;
    } else {
      i++;
    }
  }
  return runs.isEmpty ? null : runs.join('\n');
}

/// A path record's `PTH0` components joined by `/`; null when the payload is not one.
String? heapRecordPath(Uint8List bytes) {
  if (bytes.length < 12 || bytes[0] != 0x50 || bytes[1] != 0x54 || bytes[2] != 0x48 || bytes[3] != 0x30) {
    return null;
  }
  final nComp = ByteData.sublistView(bytes).getUint16(10);
  final parts = <String>[];
  var i = 12;
  for (var componentIndex = 0; componentIndex < nComp && i < bytes.length; componentIndex++) {
    final len = bytes[i];
    if (i + 1 + len > bytes.length) break;
    final part = bytes.sublist(i + 1, i + 1 + len);
    if (part.any((byte) => byte < 32 || byte >= 127)) break;
    parts.add(String.fromCharCodes(part));
    i += 1 + len;
  }
  return parts.isEmpty ? null : parts.join('/');
}

/// Every C4 record in [heapBytes], skipping bytes that do not start one.
List<HeapRecord> scanC4Records(Uint8List heapBytes, String sectionTag) {
  final out = <HeapRecord>[];
  final length = heapBytes.length;
  var i = 0;
  while (i < length) {
    if (heapBytes[i] != kHeapRecordPrefix) {
      i++;
      continue;
    }
    final frame = c4FrameAt(heapBytes, i, sectionTag);
    if (frame != null) {
      out.add(frame);
      i += frame.byteLength;
      continue;
    }
    i++;
  }
  return out;
}

/// The C4 record at [offset], or null when the bytes there are not one.
HeapRecord? c4FrameAt(Uint8List heapBytes, int offset, String sectionTag) {
  final length = heapBytes.length;
  if (offset + 3 > length || heapBytes[offset] != kHeapRecordPrefix) return null;
  final op = heapBytes[offset + 1];
  final lenByte = heapBytes[offset + 2];
  int headerLen;
  int len;
  if (lenByte == 0xff) {
    if (offset + 5 > length) return null;
    headerLen = 5;
    len = ByteData.sublistView(heapBytes).getUint16(offset + 3);
  } else {
    headerLen = 3;
    len = lenByte;
  }
  if (offset + headerLen + len > length) return null;
  return HeapRecord(
    sectionTag: sectionTag,
    offset: offset,
    opcode: op,
    payload: Uint8List.sublistView(heapBytes, offset + headerLen, offset + headerLen + len),
    headerLength: headerLen,
  );
}

/// A rectangle payload: four signed 16-bit edges.
class HeapRect {
  const HeapRect({required this.top, required this.left, required this.bottom, required this.right});

  static HeapRect? fromPayload(Uint8List payload) {
    if (payload.length != 8) return null;
    final view = ByteData.sublistView(payload);
    return HeapRect(top: view.getInt16(0), left: view.getInt16(2), bottom: view.getInt16(4), right: view.getInt16(6));
  }

  final int top;
  final int left;
  final int bottom;
  final int right;

  int get height => bottom - top;

  int get width => right - left;

  bool get isValid => bottom >= top && right >= left;

  /// This rectangle moved down by [dTop] and right by [dLeft].
  HeapRect shift(int dTop, int dLeft) =>
      HeapRect(top: top + dTop, left: left + dLeft, bottom: bottom + dTop, right: right + dLeft);

  /// The eight bytes of a bounds record payload.
  Uint8List toPayload() {
    final payload = Uint8List(8);
    ByteData.sublistView(payload)
      ..setInt16(0, top)
      ..setInt16(2, left)
      ..setInt16(4, bottom)
      ..setInt16(6, right);
    return payload;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HeapRect && other.top == top && other.left == left && other.bottom == bottom && other.right == right;

  @override
  int get hashCode => Object.hash(top, left, bottom, right);

  @override
  String toString() => 'HeapRect(t:$top l:$left b:$bottom r:$right ${width}x$height)';
}

/// The C4 records of every section of a VI.
List<HeapRecord> heapC4Records(Uint8List viBytes) => heapC4RecordsFromDecoded(decodeSections(viBytes));

/// The C4 records of the given sections.
List<HeapRecord> heapC4RecordsFromDecoded(Iterable<ViSection> decoded) => [
  for (final decodedSection in decoded) ...scanC4Records(decodedSection.bytes, decodedSection.tag),
];

/// One framed record of a heap body.
class HeapSpan {
  const HeapSpan({required this.offset, required this.length, required this.lead});

  final int offset;

  final int length;

  /// The first byte of the span.
  final int lead;

  bool get isC4Record => lead == kHeapRecordPrefix;
}

/// The framing of a heap body; [complete] when every byte after the length word was sized.
class HeapWalk {
  const HeapWalk({
    required this.spans,
    required this.coveredBytes,
    required this.bodyBytes,
    this.stoppedAtOffset,
    this.stoppedLead,
  });

  final List<HeapSpan> spans;

  final int coveredBytes;

  final int bodyBytes;

  /// Where framing stopped; null when the body was walked to its end.
  final int? stoppedAtOffset;

  /// The byte at [stoppedAtOffset].
  final int? stoppedLead;

  double get coverage => bodyBytes <= 0 ? 1.0 : coveredBytes / bodyBytes;

  bool get complete => stoppedAtOffset == null;
}

/// Whether [op] is the type-descriptor token lead.
bool isTypeDescriptorToken(int op) => op == 0x04;

bool _isObjectHeader(Uint8List body, int offset) =>
    offset + 9 <= body.length &&
    isHeapObjectHeaderLead(body[offset]) &&
    body[offset + 2] == 0x02 &&
    body[offset + 3] == 0xfe &&
    body[offset + 6] == 0xfd;

/// The byte length of the object header at [offset], 9 or 13 by oid width; 0 when the bytes
/// there are not one.
int heapObjectHeaderLength(Uint8List body, int offset) {
  if (!_isObjectHeader(body, offset)) return 0;
  return (body[offset + 7] & 0x80) != 0 && offset + 13 <= body.length ? 13 : 9;
}

/// The class code of the object header at [offset].
int heapObjectHeaderKind(Uint8List body, int offset) => body[offset + 4] << 8 | body[offset + 5];

/// An object header of [lead] and [tag] opening an object of [kind] with id [oid]: the nine-byte
/// form while the id is below 0x8000, else the thirteen-byte form.
Uint8List encodeHeapObjectHeader(int lead, int tag, int kind, int oid) {
  final wide = oid >= 0x8000;
  final out = Uint8List(wide ? 13 : 9);
  out[0] = lead;
  out[1] = tag;
  out[2] = 0x02;
  out[3] = 0xfe;
  out[4] = kind >> 8 & 0xff;
  out[5] = kind & 0xff;
  out[6] = 0xfd;
  if (wide) {
    out[7] = 0x80;
    ByteData.sublistView(out).setUint32(9, oid);
  } else {
    ByteData.sublistView(out).setUint16(7, oid);
  }
  return out;
}

/// A reference record of [lead] and [id] to the object [oid]: six bytes while the id is
/// below 0x8000, else ten.
Uint8List encodeHeapRef(int lead, int id, int oid) {
  final wide = oid >= 0x8000;
  final out = Uint8List(wide ? 10 : 6);
  out[0] = lead;
  out[1] = id;
  out[2] = 0x01;
  out[3] = 0xfd;
  if (wide) {
    out[4] = 0x80;
    ByteData.sublistView(out).setUint32(6, oid);
  } else {
    ByteData.sublistView(out).setUint16(4, oid);
  }
  return out;
}

/// The oid of the object header at [offset] whose [heapObjectHeaderLength] is [length].
int heapObjectHeaderOid(Uint8List body, int offset, int length) => length == 13
    ? body[offset + 9] << 24 | body[offset + 10] << 16 | body[offset + 11] << 8 | body[offset + 12]
    : body[offset + 7] << 8 | body[offset + 8];

/// The object header at [offset], or null when the bytes there are not one.
({int kind, int oid, int length})? heapObjectHeaderAt(Uint8List body, int offset) {
  final length = heapObjectHeaderLength(body, offset);
  if (length == 0) return null;
  return (kind: heapObjectHeaderKind(body, offset), oid: heapObjectHeaderOid(body, offset, length), length: length);
}

/// One decoded property token and, for the tagged-list form, its first item.
class HeapPropertyValue {
  const HeapPropertyValue({required this.token, required this.value, required this.length});

  final HeapPropertyToken token;

  /// The first item of a tagged list; null for the selector form or an empty list.
  final int? value;

  final int length;
}

/// The property token at [offset], or null when the bytes there are not one.
HeapPropertyValue? decodeHeapPropertyToken(Uint8List body, int offset) {
  if (offset + 2 > body.length) return null;
  if (_isObjectHeader(body, offset)) return null;
  final op = body[offset], subop = body[offset + 1];
  final token = HeapPropertyToken.lookup(op, subop);
  if (token == null) return null;
  if (token.form == PropTokenForm.selector) {
    return HeapPropertyValue(token: token, value: null, length: 2);
  }
  if (offset + 4 > body.length || !isHeapTypeTag(body[offset + 3])) return null;
  final len = _typedList(body, offset);
  if (len == null) return null;
  final count = body[offset + 2];
  final tag = body[offset + 3];
  final view = ByteData.sublistView(body);
  int? value;
  if (count == 0) {
    value = null;
  } else if (tag == 0xfd && offset + 5 <= body.length && (body[offset + 4] & 0x80) != 0) {
    value = offset + 10 <= body.length ? view.getUint32(offset + 6) : null;
  } else if ((tag == 0xfb || tag == 0xfe || tag == 0xfd) && offset + 6 <= body.length) {
    value = view.getUint16(offset + 4);
  }
  return HeapPropertyValue(token: token, value: value, length: len);
}

/// One decoded reference record.
class HeapRef {
  const HeapRef({required this.kind, required this.targetOid, required this.length});

  final HeapRefKind kind;

  final int targetOid;

  /// 6, or 10 for the u32 oid form.
  final int length;
}

/// The reference record at [offset], or null when the bytes there are not one.
HeapRef? decodeHeapRef(Uint8List body, int offset) => decodeHeapRefIn(ByteData.sublistView(body), body, offset);

/// [decodeHeapRef] with the caller's [ByteData] view of [body].
HeapRef? decodeHeapRefIn(ByteData view, Uint8List body, int offset) {
  assert(view.offsetInBytes == body.offsetInBytes && view.lengthInBytes == body.lengthInBytes);
  if (offset + 6 > body.length) return null;
  final lead = body[offset];
  if (lead < 0x14 || lead > 0x17) return null;
  if (body[offset + 2] != 0x01 || body[offset + 3] != 0xfd) return null;
  final raw = heapRawId(lead, body[offset + 1]);
  if ((body[offset + 4] & 0x80) != 0) {
    if (offset + 10 > body.length) return null;
    return HeapRef(kind: HeapRefKind.fromRaw(raw), targetOid: view.getUint32(offset + 6), length: 10);
  }
  return HeapRef(kind: HeapRefKind.fromRaw(raw), targetOid: view.getUint16(offset + 4), length: 6);
}

/// How much of a span is understood.
enum HeapDecodeTier {
  /// The record's meaning and value are decoded.
  semantic,

  /// The record's shape is known but not its meaning.
  valueKindKnown,

  /// The record is only sized.
  framed,
}

/// A span's tier; [valueKindPayloadBytes] is the part of a semantic span that is only value-kind known.
class HeapTierGrade {
  const HeapTierGrade(this.tier, {this.valueKindPayloadBytes = 0});

  final HeapDecodeTier tier;

  final int valueKindPayloadBytes;
}

/// Object kinds whose cosmetic colours [heapDecodeTier] counts as decoded.
const Set<int> kCosmClassKinds = {0x09, 0x0b, 0x0c};

/// Grades the span at [offset]; [enclosingKind] is the class code of the innermost open object,
/// null when none is open.
HeapTierGrade heapDecodeTier(Uint8List body, int offset, int lead, String sectionTag, {int? enclosingKind}) {
  const semantic = HeapTierGrade(HeapDecodeTier.semantic);
  const valueKindKnown = HeapTierGrade(HeapDecodeTier.valueKindKnown);
  const framed = HeapTierGrade(HeapDecodeTier.framed);
  if (_isObjectHeader(body, offset)) return semantic;
  if (isHeapGroupCloseLead(lead)) return semantic;
  if (isHeapGroupOpenLead(lead) && offset + 4 <= body.length && isHeapTypeTag(body[offset + 3])) {
    return semantic;
  }
  if (lead >= 0x14 && lead <= 0x17) {
    if (decodeHeapRef(body, offset) != null) return semantic;
    if (offset + 4 <= body.length && isHeapTypeTag(body[offset + 3])) return valueKindKnown;
  }
  if (lead == kHeapRecordPrefix) {
    final rec = c4FrameAt(body, offset, sectionTag);
    if (rec == null) return framed;
    if (rec.kind.isDecoded) return semantic;
    return valueKindKnown;
  }
  final attr = decodeHeapAttr(body, offset);
  if (attr != null) {
    if (attr.width == HeapAttrWidth.container) {
      if (attr.attribute.confidence == AttrConfidence.kindOnly) return valueKindKnown;
      final headerLen = body[offset] == 0xc6 && body[offset + 2] == 0xff ? 5 : 3;
      return HeapTierGrade(HeapDecodeTier.semantic, valueKindPayloadBytes: attr.length - headerLen);
    }
    if (attr.attribute == HeapAttribute.unknown) return valueKindKnown;
    if (attr.attribute.confidence == AttrConfidence.kindOnly) return valueKindKnown;
    if (attr.attribute.kind == HeapAttrKind.color) {
      if (attr.width != HeapAttrWidth.rgb && attr.width != HeapAttrWidth.f64) {
        return valueKindKnown;
      }
      if ((attr.rawTag == 0x020 || attr.rawTag == 0x021) && !kCosmClassKinds.contains(enclosingKind)) {
        return valueKindKnown;
      }
    }
    return semantic;
  }
  final pv = decodeHeapPropertyToken(body, offset);
  if (pv != null) {
    return pv.token.confidence == AttrConfidence.kindOnly ? valueKindKnown : semantic;
  }
  if (lead >> 4 == 1 && recordSkip(body, offset) == 2) return valueKindKnown;
  return framed;
}

/// Bytes of a heap body per tier, with the walk that framed them.
class HeapTierTotals {
  const HeapTierTotals({required this.walk, required this.semanticBytes, required this.valueKindBytes});

  final HeapWalk walk;

  final int semanticBytes;

  final int valueKindBytes;
}

/// Walks [body] and totals the bytes per [HeapDecodeTier].
HeapTierTotals measureHeapTiers(Uint8List body, String sectionTag) {
  final walk = walkHeapBody(body);
  final length = body.length;
  var semantic = 0, valueKind = 0;
  final enclosingBeforeOpen = <int?>[];
  int? innermost;

  for (final span in walk.spans) {
    final offset = span.offset;
    final lead = span.lead;
    final header = heapObjectHeaderAt(body, offset);
    if (header != null) {
      enclosingBeforeOpen.add(innermost);
      innermost = header.kind;
      semantic += span.length;
      continue;
    }
    if (isHeapGroupOpenLead(lead) && offset + 4 <= length && isHeapTypeTag(body[offset + 3])) {
      enclosingBeforeOpen.add(innermost);
      semantic += span.length;
      continue;
    }
    if (isHeapGroupCloseLead(lead)) {
      if (enclosingBeforeOpen.isNotEmpty) innermost = enclosingBeforeOpen.removeLast();
      semantic += span.length;
      continue;
    }
    final grade = heapDecodeTier(body, offset, lead, sectionTag, enclosingKind: innermost);
    switch (grade.tier) {
      case HeapDecodeTier.semantic:
        semantic += span.length - grade.valueKindPayloadBytes;
        valueKind += grade.valueKindPayloadBytes;
      case HeapDecodeTier.valueKindKnown:
        valueKind += span.length;
      case HeapDecodeTier.framed:
        break;
    }
  }
  return HeapTierTotals(walk: walk, semanticBytes: semantic, valueKindBytes: valueKind);
}

/// Record header: `byte0 = sizeSpec(3b)<<5 | hasAttrList(1b)<<4 | scope(2b)<<2 | tagHi(2b)`, `byte1 = tagLo`.
/// Scope 0 opens, 1 is a leaf, 2 closes; sizeSpec 0 = no value (false), 1–4 = that many value bytes,
/// 6 = `u8` length prefix with the `FF` → `u16` escape, 7 = no value (true).
int? recordSkip(Uint8List heapBytes, int offset) {
  final length = heapBytes.length;
  if (offset >= length) return null;
  final op = heapBytes[offset];
  final fixed = _fixedRecordLength[op];
  if (fixed != 0) return fixed;
  switch (op) {
    case 0xc4:
      if (offset + 3 > length) return null;
      final lenByte = heapBytes[offset + 2];
      if (lenByte == 0xff) {
        if (offset + 5 > length) return null;
        return 5 + (heapBytes[offset + 3] << 8 | heapBytes[offset + 4]);
      }
      return 3 + lenByte;
    case 0x14:
      return (offset + 4 <= length &&
              heapBytes[offset + 2] == 1 &&
              (heapBytes[offset + 3] == 0xfd || heapBytes[offset + 3] == 0xfe))
          ? _typedList(heapBytes, offset)
          : null;
    case 0x08:
    case 0x09:
    case 0x04:
      return 2;
    case 0x02:
      return (offset + 2 <= length && heapBytes[offset + 1] == 0xfe) ? 7 : null;
    case 0xc6:
      if (offset + 3 <= length && heapBytes[offset + 2] == 0xff) {
        return (offset + 5 <= length) ? 5 + (heapBytes[offset + 3] << 8 | heapBytes[offset + 4]) : null;
      }
  }
  final lo = op & 0x0f;
  if ((lo == 4 || lo == 5 || lo == 6) && op >> 4 != 0) {
    if (op >> 4 == 0xc) return (offset + 3 <= length) ? 3 + heapBytes[offset + 2] : null;
    final valueBytes = _attrNibbleValueBytes(op >> 4);
    if (valueBytes != null) return 2 + valueBytes;
  }
  final hi = op >> 4;
  if (hi == 0 || hi == 1) {
    return (offset + 4 <= length && isHeapTypeTag(heapBytes[offset + 3])) ? _typedList(heapBytes, offset) : 2;
  }
  return null;
}

/// Byte length of a record whose lead alone fixes it: the two-byte closes and the inline
/// attribute forms; zero where the bytes after the lead decide.
final Uint8List _fixedRecordLength = () {
  final table = Uint8List(0x100);
  for (var op = 0; op < 0x100; op++) {
    final lo = op & 0x0f, hi = op >> 4;
    if (op == 0x04 || op == 0x08 || op == 0x09) {
      table[op] = 2;
    } else if ((lo == 4 || lo == 5 || lo == 6) && hi != 0 && hi != 1 && hi != 0xc) {
      table[op] = 2 + (_attrNibbleValueBytes(hi) ?? -2);
    }
  }
  return table;
}();

int? _typedList(Uint8List heapBytes, int offset) {
  final length = heapBytes.length;
  if (offset + 4 > length) return null;
  final count = heapBytes[offset + 2];
  final tag = heapBytes[offset + 3];
  if (tag == 0xfb) {
    final end = offset + 4 + 2 * count;
    return end <= length ? end - offset : null;
  }
  if (tag == 0xfe || tag == 0xfd) {
    var pos = offset + 3;
    for (var itemIndex = 0; itemIndex < count; itemIndex++) {
      final isEscape = pos + 1 < length && heapBytes[pos] == 0xfd && (heapBytes[pos + 1] & 0x80) != 0;
      final step = isEscape ? 7 : 3;
      if (pos + step > length) return null;
      pos += step;
    }
    return pos - offset;
  }
  return null;
}

/// Frames [body] into spans from offset 4, stopping at the first byte [recordSkip] cannot size.
HeapWalk walkHeapBody(Uint8List body) {
  final spans = <HeapSpan>[];
  final length = body.length;
  if (length < 4) return HeapWalk(spans: spans, coveredBytes: 0, bodyBytes: 0);
  final bodyBytes = length - 4;
  var i = 4;
  var covered = 0;
  while (i < length) {
    final step = recordSkip(body, i);
    if (step == null || i + step > length) {
      return HeapWalk(
        spans: spans,
        coveredBytes: covered,
        bodyBytes: bodyBytes,
        stoppedAtOffset: i,
        stoppedLead: body[i],
      );
    }
    spans.add(HeapSpan(offset: i, length: step, lead: body[i]));
    covered += step;
    i += step;
  }
  return HeapWalk(spans: spans, coveredBytes: covered, bodyBytes: bodyBytes);
}

/// Replays a heap body as an object tree: [onObjectOpen] returns the scope for each object
/// header at [offset], a group keeps the scope it opened in, and [onRecord] sees every other
/// record's offset, byte length and lead with the innermost scope. The walk stops at the first
/// record [recordSkip] cannot size.
void walkHeapObjects<T extends Object>(
  Uint8List body, {
  required T Function(int offset, int kind, int oid, T? parent) onObjectOpen,
  void Function(int offset, int length, int lead, T? enclosing)? onRecord,
  void Function(int groupTag, T? enclosing)? onGroupOpen,
  void Function(int groupTag, T? enclosing)? onGroupClose,
}) {
  final scopes = <T?>[];
  final groupTags = <int?>[];
  final length = body.length;
  var offset = 4;
  while (offset < length) {
    final step = recordSkip(body, offset);
    if (step == null || offset + step > length) return;
    final lead = body[offset];
    final enclosing = scopes.isEmpty ? null : scopes.last;
    final headerLength = isHeapObjectHeaderLead(lead) ? heapObjectHeaderLength(body, offset) : 0;
    if (headerLength != 0) {
      final kind = heapObjectHeaderKind(body, offset);
      final oid = heapObjectHeaderOid(body, offset, headerLength);
      scopes.add(onObjectOpen(offset, kind, oid, enclosing));
      groupTags.add(null);
    } else if (isHeapGroupOpenLead(lead) && offset + 4 <= length && isHeapTypeTag(body[offset + 3])) {
      scopes.add(enclosing);
      groupTags.add(body[offset + 1]);
      onGroupOpen?.call(body[offset + 1], enclosing);
    } else if (isHeapGroupCloseLead(lead)) {
      if (scopes.isNotEmpty) {
        scopes.removeLast();
        final closedTag = groupTags.removeLast();
        if (closedTag != null) onGroupClose?.call(closedTag, scopes.isEmpty ? null : scopes.last);
      }
    } else {
      onRecord?.call(offset, step, lead, enclosing);
    }
    offset += step;
  }
}

/// C4 record count per opcode across every section of a VI.
Map<int, int> heapOpcodeHistogram(Uint8List viBytes) {
  final hist = <int, int>{};
  for (final record in heapC4Records(viBytes)) {
    hist[record.opcode] = (hist[record.opcode] ?? 0) + 1;
  }
  return hist;
}
