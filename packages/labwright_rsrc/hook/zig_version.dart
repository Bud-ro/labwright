import 'dart:io';

final _pinned = RegExp(r'\.minimum_zig_version\s*=\s*"([^"]+)"');

String? pinnedZigVersion(String buildZon) => _pinned.firstMatch(buildZon)?.group(1);

String? zigVersionMismatch({
  required String found,
  required String pinned,
  required String path,
  required String environment,
  required String define,
}) {
  final version = found.trim();
  if (version == pinned) return null;
  return 'labwright_rsrc builds with Zig $pinned, the version native/rsrc/zig/build.zig.zon pins, but the Zig at '
      '$path is ${version.isEmpty ? 'of no stated version' : version}; set $environment or the `$define` user-define '
      'to a Zig $pinned.';
}

String locateExecutable(String name, {Map<String, String>? environment, bool? windows}) {
  final isWindows = windows ?? Platform.isWindows;
  final separator = isWindows ? r'\' : '/';
  if (name.contains('/') || name.contains(separator)) return File(name).absolute.path;
  final variables = environment ?? Platform.environment;
  final directories = (variables['PATH'] ?? variables['Path'] ?? '').split(isWindows ? ';' : ':');
  final suffixes = isWindows && !name.toLowerCase().endsWith('.exe') ? ['.exe', ''] : [''];
  for (final directory in directories.where((d) => d.isNotEmpty)) {
    for (final suffix in suffixes) {
      final candidate = '$directory$separator$name$suffix';
      if (File(candidate).existsSync()) return candidate;
    }
  }
  return name;
}
