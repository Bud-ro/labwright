import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_vi_inspector/src/hex_view.dart';

void main() {
  test('a row gives the offset, sixteen bytes in hex and their text', () {
    final bytes = Uint8List.fromList([
      ...latin1.encode('RSRC\r\n'),
      0,
      3,
      ...List.filled(12, 0x41),
    ]);
    expect(
      hexRow(bytes, 0),
      '00000000  52 53 52 43 0d 0a 00 03 41 41 41 41 41 41 41 41  RSRC....AAAAAAAA',
    );
    expect(hexRow(bytes, 1), '00000010  41 41 41 41${'   ' * 12}  AAAA');
  });
}
