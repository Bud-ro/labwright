import 'dart:typed_data';

import 'package:labwright_seq/src/byte_layout.dart';
import 'package:test/test.dart';

void main() {
  test('each scalar field writes the bytes its reader decodes, in its own width and endianness', () {
    const rows = <(Scalar, int, List<int>)>[
      (U8(1), 0xab, [0, 0xab, 0, 0, 0, 0]),
      (U16(1), 0xabcd, [0, 0xab, 0xcd, 0, 0, 0]),
      (U16(1, endian: Endian.little), 0xabcd, [0, 0xcd, 0xab, 0, 0, 0]),
      (U32(1), 0x01020304, [0, 1, 2, 3, 4, 0]),
      (U32(1, endian: Endian.little), 0x01020304, [0, 4, 3, 2, 1, 0]),
      (I16(1), -2, [0, 0xff, 0xfe, 0, 0, 0]),
      (I32(1), -2, [0, 0xff, 0xff, 0xff, 0xfe, 0]),
      (PackedWord(1), 0x1234, [0, 0x12, 0x34, 0, 0, 0]),
    ];
    for (final (field, value, bytes) in rows) {
      final view = ByteData(6);
      field.write(view, value);
      expect(Uint8List.view(view.buffer), bytes, reason: field.typeName);
      expect(field.read(view), value, reason: field.typeName);
    }
  });

  test('a packed word keeps the width it had; floats, codes and word lists write in place', () {
    final wide = ByteData(4)..setUint32(0, 0x80000005);
    const PackedWord(0).write(wide, 0x12345);
    expect(Uint8List.view(wide.buffer), [0x80, 0x01, 0x23, 0x45]);
    expect(const PackedWord(0).read(wide), 0x12345);
    final view = ByteData(12);
    const F32(0).write(view, 1.5);
    const FourCc(4).write(view, 'LVIN');
    const U16List(8, length: 2).setAt(view, 1, 0x0102);
    expect(const F32(0).read(view), 1.5);
    expect(const FourCc(4).read(view), 'LVIN');
    expect(const U16List(8, length: 2).read(view), [0, 0x0102]);
    const U32List(8, length: 1).setAt(view, 0, 7);
    expect(const U32List(8, length: 1).read(view), [7]);
  });

  test('a layout knows its size, whether a length fits it, and the bytes its unknown fields cover', () {
    const fixed = ByteLayout([U32(0), U16(4), Bytes(6, size: 2)]);
    const open = ByteLayout([U32(0), U32List(4, count: U32(0))]);
    const tail = ByteLayout([U32(0), Unknown(4, size: 4), Bytes(8, size: 8, optional: true)]);
    expect((fixed.size, fixed.minSize, fixed.fits(8), fixed.fits(9)), (8, 8, true, false));
    expect((open.size, open.minSize, open.fits(4), open.fits(3)), (null, 4, true, false));
    expect((tail.size, tail.minSize, tail.fits(8), tail.fits(16)), (null, 8, true, true));
    expect((tail.unknownBytes(16), tail.unknownBytes(6), tail.unknownBytes(2)), (4, 2, 0));
    expect(const ByteLayout([U32(0), Bytes(4, size: 4, optional: true), U32(8)]).optionalsTrail, isFalse);
    expect(tail.optionalsTrail, isTrue);
    expect(const ByteLayout([U32(0), U32(8)]).isContiguous, isFalse);
    expect(const ByteLayout([U32(0), Bytes(4), U32(0)]).isContiguous, isTrue);
  });
}
