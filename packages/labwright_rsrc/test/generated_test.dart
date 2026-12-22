import 'dart:io';

import 'package:test/test.dart';

import '../tool/gen_tables.dart';

void main() {
  test('the generated tables match the library they are generated from', () async {
    expect(
      await formatted(generateTables()),
      File(output).readAsStringSync(),
      reason: 'run dart run tool/gen_tables.dart',
    );
    for (final MapEntry(key: path, value: combinator) in barrels.entries) {
      expect(await formatted(generateBarrel(combinator)), File(path).readAsStringSync(), reason: path);
    }
  });

  test('the embedded description matches the description files', () async {
    expect(
      await formatted(generateEmbedded()),
      File(embedded).readAsStringSync(),
      reason: 'run dart run tool/gen_tables.dart',
    );
  });

  test('the native bindings match the functions of the description', () async {
    expect(
      await formatted(generateNative()),
      File(native).readAsStringSync(),
      reason: 'run dart run tool/gen_tables.dart',
    );
  });

  test('formatting keeps text outside ASCII', () async {
    const source = "const text = 'Not A Path…';\n";
    expect(await formatted(source), source);
  });
}
