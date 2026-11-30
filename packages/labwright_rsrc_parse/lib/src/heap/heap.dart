/// What the editing layer writes into a C4 record heap, the body of an `FPHb`/`BDHb` section:
/// object headers, reference records and C4 records, and the rectangle a bounds record holds.
/// The native parser frames and decodes the records, see the `span` table of a document parsed
/// with spans.
library;

import 'dart:typed_data';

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
