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
    final name = Platform.isWindows ? 'zig.exe' : 'zig';
    final exe = File('${dir.path}${Platform.pathSeparator}$name')..writeAsStringSync('');
    final list = Platform.isWindows ? ';' : ':';
    final missing = '${dir.path}${Platform.pathSeparator}nonexistent';
    expect(locateExecutable('zig', environment: {'PATH': '$missing$list${dir.path}'}), exe.path);
    expect(locateExecutable('zig', environment: {'PATH': missing}), 'zig');
  });

  test('on POSIX, PATH is split at colons and names are taken as they are', () {
    final files = {'/opt/zig/zig', '/usr/bin/zig.exe'};
    String locate(String name, String path) =>
        locateExecutable(name, environment: {'PATH': path}, windows: false, exists: files.contains);
    expect(locate('zig', '/nonexistent::/opt/zig'), '/opt/zig/zig');
    expect(locate('zig', '/opt/zig/'), '/opt/zig/zig');
    expect(locate('zig', '/usr/bin'), 'zig');
    expect(locateExecutable('zig', environment: {'Path': '/opt/zig'}, windows: false, exists: files.contains), 'zig');
  });

  test('on Windows, PATH is split at semicolons, its key matches in any case and a bare name gains .exe', () {
    final files = {r'C:\Program Files\zig\zig.exe', r'D:\tools\zig.cmd', r'C:\zig\zig'};
    String locate(String name, Map<String, String> environment) =>
        locateExecutable(name, environment: environment, windows: true, exists: files.contains);
    expect(locate('zig', {'Path': r'C:\nonexistent;;"C:\Program Files\zig"'}), r'C:\Program Files\zig\zig.exe');
    expect(locate('zig', {'path': r'C:\Program Files\zig\'}), r'C:\Program Files\zig\zig.exe');
    expect(locate('zig', {'PATH': r'C:\Program Files\zig'}), r'C:\Program Files\zig\zig.exe');
    expect(locate('zig.exe', {'PATH': r'C:\Program Files\zig'}), r'C:\Program Files\zig\zig.exe');
    expect(locate('zig.cmd', {'PATH': r'D:\tools'}), r'D:\tools\zig.cmd');
    expect(locate('zig', {'PATH': r'D:\tools;C:\zig'}), 'zig');
    expect(locate('zig', {}), 'zig');
  });
}
