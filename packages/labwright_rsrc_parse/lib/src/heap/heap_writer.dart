/// Re-emits C4 record heaps from their decoded records: object headers, references, group
/// opens and closes, rectangle records and nibble-sized attributes are written from their
/// fields; every other payload is copied verbatim behind a modelled header.
library;

import 'dart:typed_data';

import '../block_writer.dart';
import '../blocks/DFDS_default_data_space.dart' show DfdsContext, ViDataSpace;
import '../blocks/vers_version.dart';
import 'heap.dart';

/// A re-emitted heap body and how many of its bytes came from the model versus verbatim copies.
class HeapWriteResult {
  HeapWriteResult({
    required this.bytes,
    required this.modelBytes,
    required this.copiedBytes,
    required this.modelBugs,
  });

  final Uint8List bytes;

  final int modelBytes;

  final int copiedBytes;

  /// Records the model expected to re-emit but whose re-emission did not match the bytes.
  final int modelBugs;

  int get bodyBytes => modelBytes + copiedBytes;
}

class _Modeled {
  const _Modeled(this.prefix, this.length, {this.expected = false, this.retained = 0});

  final Uint8List prefix;

  final int length;

  final bool expected;

  final int retained;
}

final _Modeled _nothing = _Modeled(Uint8List(0), 0);

bool _c4RetainsInterior(HeapShape shape) => switch (shape) {
  HeapShape.string || HeapShape.stringTable || HeapShape.helpText || HeapShape.path || HeapShape.container => true,
  HeapShape.rectangle || HeapShape.none => false,
};

bool _isObjectHeaderLead(int lead) => lead >= 0x10 && lead <= 0x12;

bool _isGroupOpenLead(int lead) => lead >= 0x10 && lead <= 0x13;

bool _isGroupCloseLead(int lead) => lead >= 0x08 && lead <= 0x0b;

bool _isTypeTag(int tagByte) => tagByte == 0xfb || tagByte == 0xfe || tagByte == 0xfd;

int _objectHeaderLength(Uint8List body, int offset) {
  if (offset + 9 > body.length ||
      !_isObjectHeaderLead(body[offset]) ||
      body[offset + 2] != 0x02 ||
      body[offset + 3] != 0xfe ||
      body[offset + 6] != 0xfd) {
    return 0;
  }
  return (body[offset + 7] & 0x80) != 0 && offset + 13 <= body.length ? 13 : 9;
}

int _referenceLength(Uint8List body, int offset) {
  if (offset + 6 > body.length) return 0;
  final lead = body[offset];
  if (lead < 0x14 || lead > 0x17 || body[offset + 2] != 0x01 || body[offset + 3] != 0xfd) return 0;
  if ((body[offset + 4] & 0x80) == 0) return 6;
  return offset + 10 > body.length ? 0 : 10;
}

int _c4HeaderLength(Uint8List body, int offset) {
  final length = body.length;
  if (offset + 3 > length) return 0;
  if (body[offset + 2] != 0xff) return offset + 3 + body[offset + 2] > length ? 0 : 3;
  if (offset + 5 > length) return 0;
  return offset + 5 + (body[offset + 3] << 8 | body[offset + 4]) > length ? 0 : 5;
}

int? _attrNibbleValueBytes(int nibble) => switch (nibble) {
  0x0 || 0xe => 0,
  0x2 => 1,
  0x4 => 2,
  0x6 => 3,
  0x8 => 4,
  _ => null,
};

int _attributeLength(Uint8List body, int offset) {
  final length = body.length;
  if (offset + 2 > length) return 0;
  final op = body[offset];
  if (op == 0xc5 || op == 0xc6) {
    if (offset + 3 > length) return 0;
    var headerLen = 3;
    var len = body[offset + 2];
    if (op == 0xc6 && len == 0xff) {
      if (offset + 5 > length) return 0;
      headerLen = 5;
      len = body[offset + 3] << 8 | body[offset + 4];
    }
    return offset + headerLen + len > length ? 0 : headerLen + len;
  }
  final lo = op & 0xf, hi = op >> 4;
  if (lo != 4 && lo != 5 && lo != 6) return 0;
  final valueBytes = _attrNibbleValueBytes(hi);
  if (valueBytes == null) return 0;
  if (hi == 0x0 && op != 0x04 && offset + 4 <= length && _isTypeTag(body[offset + 3])) return 0;
  return offset + 2 + valueBytes > length ? 0 : 2 + valueBytes;
}

int? _typedList(Uint8List body, int offset) {
  final length = body.length;
  if (offset + 4 > length) return null;
  final count = body[offset + 2];
  final tag = body[offset + 3];
  if (tag == 0xfb) {
    final end = offset + 4 + 2 * count;
    return end <= length ? end - offset : null;
  }
  if (tag == 0xfe || tag == 0xfd) {
    var pos = offset + 3;
    for (var itemIndex = 0; itemIndex < count; itemIndex++) {
      final isEscape = pos + 1 < length && body[pos] == 0xfd && (body[pos + 1] & 0x80) != 0;
      final step = isEscape ? 7 : 3;
      if (pos + step > length) return null;
      pos += step;
    }
    return pos - offset;
  }
  return null;
}

int? _recordSkip(Uint8List body, int offset) {
  final length = body.length;
  if (offset >= length) return null;
  final op = body[offset];
  final lo = op & 0x0f, hi = op >> 4;
  switch (op) {
    case 0xc4:
      if (offset + 3 > length) return null;
      final lenByte = body[offset + 2];
      if (lenByte == 0xff) {
        if (offset + 5 > length) return null;
        return 5 + (body[offset + 3] << 8 | body[offset + 4]);
      }
      return 3 + lenByte;
    case 0x14:
      return (offset + 4 <= length && body[offset + 2] == 1 && (body[offset + 3] == 0xfd || body[offset + 3] == 0xfe))
          ? _typedList(body, offset)
          : null;
    case 0x08:
    case 0x09:
    case 0x04:
      return 2;
    case 0x02:
      return (offset + 2 <= length && body[offset + 1] == 0xfe) ? 7 : null;
    case 0xc6:
      if (offset + 3 <= length && body[offset + 2] == 0xff) {
        return (offset + 5 <= length) ? 5 + (body[offset + 3] << 8 | body[offset + 4]) : null;
      }
  }
  if ((lo == 4 || lo == 5 || lo == 6) && hi != 0) {
    if (hi == 0xc) return (offset + 3 <= length) ? 3 + body[offset + 2] : null;
    final valueBytes = _attrNibbleValueBytes(hi);
    if (valueBytes != null) return 2 + valueBytes;
  }
  if (hi == 0 || hi == 1) {
    return (offset + 4 <= length && _isTypeTag(body[offset + 3])) ? _typedList(body, offset) : 2;
  }
  return null;
}

typedef _Span = ({int offset, int length});

({List<_Span> spans, int end}) _frame(Uint8List body) {
  final spans = <_Span>[];
  var offset = 4;
  while (offset < body.length) {
    final step = _recordSkip(body, offset);
    if (step == null || offset + step > body.length) break;
    spans.add((offset: offset, length: step));
    offset += step;
  }
  return (spans: spans, end: offset);
}

_Modeled _modelRecord(Uint8List body, int offset, int spanLength) {
  final lead = body[offset];
  final headerLength = _objectHeaderLength(body, offset);
  if (headerLength != 0) {
    final out = Uint8List(headerLength);
    out[0] = body[offset];
    out[1] = body[offset + 1];
    out[2] = 0x02;
    out[3] = 0xfe;
    out[4] = body[offset + 4];
    out[5] = body[offset + 5];
    out[6] = 0xfd;
    if (headerLength == 13) {
      out[7] = 0x80;
      out.setRange(9, 13, body, offset + 9);
    } else {
      out.setRange(7, 9, body, offset + 7);
    }
    return _Modeled(out, headerLength, expected: true);
  }

  final referenceLength = _referenceLength(body, offset);
  if (referenceLength != 0) {
    final out = Uint8List(referenceLength);
    out[0] = body[offset];
    out[1] = body[offset + 1];
    out[2] = 0x01;
    out[3] = 0xfd;
    if (referenceLength == 10) {
      out[4] = 0x80;
      out.setRange(6, 10, body, offset + 6);
    } else {
      out.setRange(4, 6, body, offset + 4);
    }
    return _Modeled(out, referenceLength, expected: true);
  }

  if (_isGroupCloseLead(lead) && spanLength == 2) {
    return _Modeled(Uint8List.sublistView(body, offset, offset + 2), 2, expected: true);
  }

  if (lead == kHeapRecordPrefix) {
    final headerLen = _c4HeaderLength(body, offset);
    if (headerLen == 0) return _nothing;
    final shape = HeapOpcode.fromByte(body[offset + 1]).shape;
    final payloadLength = spanLength - headerLen;
    if (shape == HeapShape.rectangle && payloadLength == 8) {
      final out = Uint8List(11);
      out[0] = kHeapRecordPrefix;
      out[1] = body[offset + 1];
      out[2] = 0x08;
      out.setRange(3, 11, body, offset + headerLen);
      return _Modeled(out, 11, expected: true);
    }
    return _Modeled(
      Uint8List.sublistView(body, offset, offset + headerLen),
      headerLen,
      expected: true,
      retained: _c4RetainsInterior(shape) ? payloadLength : 0,
    );
  }

  final attributeLength = _attributeLength(body, offset);
  if (attributeLength != 0) {
    return _Modeled(Uint8List.sublistView(body, offset, offset + attributeLength), attributeLength, expected: true);
  }

  if (_isGroupOpenLead(lead)) {
    if (spanLength >= 4 && _isTypeTag(body[offset + 3])) {
      return _Modeled(Uint8List.sublistView(body, offset, offset + 3), 3, expected: true, retained: spanLength - 3);
    }
    if (spanLength == 2) {
      return _Modeled(Uint8List.sublistView(body, offset, offset + 2), 2, expected: true);
    }
  }

  return _nothing;
}

/// How many bytes of a heap body the model re-emits versus copies verbatim.
class HeapContentSplit {
  const HeapContentSplit({required this.modelBytes, required this.copiedBytes, required this.modelBugs});

  final int modelBytes;
  final int copiedBytes;

  /// Records the model expected to re-emit but whose re-emission did not match the bytes.
  final int modelBugs;
}

/// Counts the bytes of [body] the model re-emits without writing them; a `DFDS` with its
/// context and every tag with a writer ([BlockTag.hasWriter]) are whole-block models, any
/// other body is walked record by record.
HeapContentSplit attributeHeapBody(
  Uint8List body, [
  String? sectionTag,
  DfdsContext? dfdsContext,
  ViVersionWord? version,
]) {
  if (_wholeBlockBytes(sectionTag, body, dfdsContext, version) != null) {
    return HeapContentSplit(modelBytes: body.length, copiedBytes: 0, modelBugs: 0);
  }
  if (body.length < 4) {
    return HeapContentSplit(modelBytes: 0, copiedBytes: body.length, modelBugs: 0);
  }
  var model = 0;
  var copied = 4;
  var bugs = 0;
  final framed = _frame(body);
  for (final span in framed.spans) {
    final m = _modelRecord(body, span.offset, span.length);
    final modelLen = _verifiedModelLength(body, span.offset, m);
    if (m.length > 0 && modelLen == 0 && m.expected) bugs++;
    model += modelLen;
    copied += span.length - modelLen;
  }
  copied += body.length - framed.end;
  return HeapContentSplit(modelBytes: model, copiedBytes: copied, modelBugs: bugs);
}

Uint8List? _wholeBlockBytes(String? sectionTag, Uint8List body, DfdsContext? dfdsContext, ViVersionWord? version) {
  if (sectionTag == 'DFDS') return dfdsContext == null ? null : ViDataSpace(body, dfdsContext).serialize();
  return sectionTag == null ? null : serializeBlockPayload(sectionTag, body, version: version);
}

int _verifiedModelLength(Uint8List body, int offset, _Modeled m) {
  if (m.length == 0) return 0;
  for (var i = 0; i < m.length; i++) {
    if (m.prefix[i] != body[offset + i]) return 0;
  }
  return m.length + m.retained;
}

/// Re-emits [body]: modelled records from their fields, everything else copied verbatim.
HeapWriteResult serializeHeapBody(
  Uint8List body, [
  String? sectionTag,
  DfdsContext? dfdsContext,
  ViVersionWord? version,
]) {
  if (_wholeBlockBytes(sectionTag, body, dfdsContext, version) case final bytes?) {
    return HeapWriteResult(bytes: bytes, modelBytes: body.length, copiedBytes: 0, modelBugs: 0);
  }

  final out = BytesBuilder(copy: false);
  var model = 0;
  var copied = 0;
  var bugs = 0;

  if (body.length < 4) {
    out.add(body);
    return HeapWriteResult(bytes: body, modelBytes: 0, copiedBytes: body.length, modelBugs: 0);
  }

  out.add(Uint8List.sublistView(body, 0, 4));
  copied += 4;

  final framed = _frame(body);
  for (final span in framed.spans) {
    final offset = span.offset;
    final m = _modelRecord(body, offset, span.length);
    final modelLen = _verifiedModelLength(body, offset, m);
    if (m.length > 0 && modelLen == 0 && m.expected) bugs++;

    if (modelLen > 0) {
      out.add(m.prefix);
      if (m.retained > 0) {
        out.add(Uint8List.sublistView(body, offset + m.length, offset + m.length + m.retained));
      }
      model += modelLen;
    }
    final rest = span.length - modelLen;
    if (rest > 0) {
      out.add(Uint8List.sublistView(body, offset + modelLen, offset + span.length));
      copied += rest;
    }
  }

  if (framed.end < body.length) {
    out.add(Uint8List.sublistView(body, framed.end));
    copied += body.length - framed.end;
  }

  return HeapWriteResult(bytes: out.toBytes(), modelBytes: model, copiedBytes: copied, modelBugs: bugs);
}
