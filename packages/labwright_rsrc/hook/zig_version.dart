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

String locateExecutable(
  String name, {
  Map<String, String>? environment,
  bool? windows,
  bool Function(String path)? exists,
}) {
  final isWindows = windows ?? Platform.isWindows;
  final separator = isWindows ? r'\' : '/';
  if (name.contains('/') || name.contains(separator)) return File(name).absolute.path;
  final variables = environment ?? Platform.environment;
  final path =
      variables['PATH'] ??
      (isWindows ? variables.entries.where((e) => e.key.toUpperCase() == 'PATH').firstOrNull?.value : null) ??
      '';
  final file = isWindows && !name.contains('.') ? '$name.exe' : name;
  final found = exists ?? (String candidate) => File(candidate).existsSync();
  for (final entry in path.split(isWindows ? ';' : ':')) {
    final directory = isWindows && entry.length > 1 && entry.startsWith('"') && entry.endsWith('"')
        ? entry.substring(1, entry.length - 1)
        : entry;
    if (directory.isEmpty) continue;
    final trailing = directory.endsWith(separator) || (isWindows && directory.endsWith('/'));
    final candidate = trailing ? '$directory$file' : '$directory$separator$file';
    if (found(candidate)) return candidate;
  }
  return name;
}
