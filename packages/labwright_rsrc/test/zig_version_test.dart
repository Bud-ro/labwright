import 'dart:io';

import 'package:test/test.dart';

import '../hook/zig_version.dart';

void main() {
  test('the pinned Zig version is the one build.zig.zon states', () {
    final zon = File('../../native/rsrc/zig/build.zig.zon').readAsStringSync();
    expect(pinnedZigVersion(zon), '0.17.1');
    expect(pinnedZigVersion('.{ .name = .x }'), isNull);
  });

  test('only the pinned version passes, and a mismatch names the Zig found, its path and how to choose another', () {
    String? check(String found) =>
        zigVersionMismatch(found: found, pinned: '0.17.1', path: '/opt/zig/zig', environment: 'ZIG', define: 'zig');
    expect(check('0.17.1\n'), isNull);
    for (final other in ['0.15.2', '0.17.0', '0.17.10', '0.18.0-dev.1+abc', '']) {
      final message = check(other)!;
      expect(message, contains('/opt/zig/zig'));
      expect(message, contains('0.17.1'));
      expect(message, contains('ZIG'));
      expect(message, contains('`zig` user-define'));
      if (other.isNotEmpty) expect(message, contains(other));
    }
  });

  test('a bare executable name is found on PATH', () {
    final dir = Directory.systemTemp.createTempSync('zig_version_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final exe = File('${dir.path}/zig')..writeAsStringSync('');
    expect(locateExecutable('zig', environment: {'PATH': '/nonexistent:${dir.path}'}, windows: false), exe.path);
    expect(locateExecutable('zig', environment: {'PATH': '/nonexistent'}, windows: false), 'zig');
  });
}
