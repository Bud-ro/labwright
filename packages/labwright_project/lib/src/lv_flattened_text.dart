import 'dart:typed_data';

/// The text form a library file's `Bin` properties take, such as `NI.LVClass.FlattenedPrivateDataCTL`
/// and `NI.Lib.Icon`: six bits per character, each the character's code less `!` (0x21), most
/// significant first; characters outside `!`..`` ` `` are ignored.
Uint8List lvFlattenedTextBytes(String text) {
  final out = Uint8List(text.length * 6 ~/ 8);
  var accumulator = 0, bits = 0, length = 0;
  for (final unit in text.codeUnits) {
    if (unit < 0x21 || unit > 0x60) continue;
    accumulator = ((accumulator << 6) | (unit - 0x21)) & 0x3fff;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out[length++] = (accumulator >> bits) & 0xff;
    }
  }
  return Uint8List.sublistView(out, 0, length);
}

/// The fields, in order, of a `Bin` property's bytes that flatten a byte array: the value's type
/// descriptors, then the array. A field with [expected] bytes holds them in every such value; the
/// [array] field is as long as [length] says.
enum LvFlattenedByteArrayField {
  /// The LabVIEW version that saved the value: the number the root's `LVVersion` spells in hex.
  version(4),
  typeCount(4, [0, 0, 0, 2]),

  /// Type 0, the element: a five-byte descriptor of type code 5, an unsigned byte, whose last byte
  /// is not yet decoded.
  elementType(5, [0, 5, 0, 5, 0]),

  /// Type 1, the value: a twelve-byte descriptor of type code 0x40, an array of one dimension of
  /// variable size, of type 0.
  arrayType(12, [0, 0x0c, 0, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0]),

  /// One top-level type, type 1.
  topTypes(4, [0, 1, 0, 1]),
  length(4),
  array(null),

  /// TODO: not yet decoded; zero in every value seen.
  unknownTrailer(4, [0, 0, 0, 0]);

  const LvFlattenedByteArrayField(this.size, [this.expected]);
  final int? size;
  final List<int>? expected;
}

/// The array that [bytes], a `Bin` property's bytes, flatten; null when they flatten anything else.
Uint8List? lvFlattenedByteArray(Uint8List bytes) {
  Uint8List? array;
  var at = 0, arrayLength = 0;
  for (final field in LvFlattenedByteArrayField.values) {
    final size = field.size ?? arrayLength;
    if (at + size > bytes.length) return null;
    if (field.expected case final expected?) {
      for (var i = 0; i < size; i++) {
        if (bytes[at + i] != expected[i]) return null;
      }
    }
    switch (field) {
      case LvFlattenedByteArrayField.length:
        arrayLength = ByteData.sublistView(bytes, at, at + size).getUint32(0);
      case LvFlattenedByteArrayField.array:
        array = Uint8List.sublistView(bytes, at, at + size);
      default:
    }
    at += size;
  }
  return at == bytes.length ? array : null;
}
