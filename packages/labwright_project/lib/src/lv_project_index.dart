import 'dart:io';

import 'lv_library_file.dart';

/// The directories an interactive scan of a project tree visits at most, so a scan rooted too
/// high never walks a whole disk.
const int kLvProjectScanDirectoryBudget = 4000;

/// The files of the directories under [root], in depth-first order, stepping over directories
/// that cannot be listed; with [directoryBudget], visiting at most that many directories, and
/// with [skipHidden], none whose name starts with a dot.
Iterable<File> lvWalkProjectFiles(Directory root, {int? directoryBudget, bool skipHidden = false}) sync* {
  final stack = <Directory>[root];
  var visited = 0;
  while (stack.isNotEmpty && (directoryBudget == null || visited < directoryBudget)) {
    final List<FileSystemEntity> entries;
    try {
      entries = stack.removeLast().listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    visited++;
    for (final entity in entries) {
      if (entity is Directory) {
        final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty, orElse: () => '');
        if (!skipHidden || !name.startsWith('.')) stack.add(entity);
      } else if (entity is File) {
        yield entity;
      }
    }
  }
}

/// Library, class, XControl and XNode files, and each member's file by its library-qualified
/// name; resolves a VI's link entries to files.
class LvProjectIndex {
  LvProjectIndex._(this.libraries, this.unreadable, this._topLevel, this._members);

  /// Indexes [libraries], library files by their paths: a library no other one lists as a member
  /// is named by its file name, and a member by its owner's name and then its own. Paths are kept
  /// in the form [resolveLibraryUrl] gives, so a member's path and its library's agree.
  factory LvProjectIndex.of(Map<String, LvLibraryFile> files, {List<String> unreadable = const []}) {
    final libraries = {for (final MapEntry(:key, :value) in files.entries) _normal(key): value};
    final owned = <String>{};
    final members = <String, Map<String, String>>{};
    for (final MapEntry(key: path, value: library) in libraries.entries) {
      final byName = members[path] = {};
      for (final (path: _, :item) in library.descendants) {
        final file = item.url == null || item.type.isReference ? null : resolveLibraryUrl(path, item.url!);
        if (file == null) continue;
        byName[item.name] = file;
        if (item.type.isLibrary) owned.add(file);
      }
    }
    final topLevel = {
      for (final path in libraries.keys)
        if (!owned.contains(path)) _fileName(path): path,
    };
    return LvProjectIndex._(libraries, unreadable, topLevel, members);
  }

  /// Reads every library, class, XControl and XNode file under [root] that [lvWalkProjectFiles]
  /// reaches, within [directoryBudget] and past hidden directories when asked; a file that cannot
  /// be read or parsed is left out and listed in [unreadable].
  factory LvProjectIndex.scan(Directory root, {int? directoryBudget, bool skipHidden = false}) {
    final libraries = <String, LvLibraryFile>{};
    final unreadable = <String>[];
    for (final entity in lvWalkProjectFiles(root, directoryBudget: directoryBudget, skipHidden: skipHidden)) {
      final kind = LvLibraryKind.ofPath(entity.path);
      if (kind == null || kind == LvLibraryKind.project) continue;
      try {
        libraries[entity.path] = LvLibraryFile.parse(entity.readAsBytesSync());
      } on FileSystemException {
        unreadable.add(entity.path);
      } on FormatException {
        unreadable.add(entity.path);
      }
    }
    return LvProjectIndex.of(libraries, unreadable: unreadable);
  }

  /// Every library file indexed, by its path.
  final Map<String, LvLibraryFile> libraries;

  /// The paths of the library files a scan could not read or parse.
  final List<String> unreadable;
  final Map<String, String> _topLevel;
  final Map<String, Map<String, String>> _members;

  /// The file a library-qualified name denotes, such as [`MB Master.lvlib`, `Read Coils.vi`].
  String? fileOf(List<String> qualifiedName) {
    if (qualifiedName.isEmpty) return null;
    var file = _topLevel[qualifiedName.first];
    for (var i = 1; i < qualifiedName.length && file != null; i++) {
      file = _members[file]?[qualifiedName[i]];
    }
    return file;
  }

  /// The file a link of the VI at [viPath] denotes: its relative path's components resolved from
  /// the VI's directory when that file exists, else its qualified name through the libraries.
  String? fileOfLink({required List<String> qualifiedName, List<String>? relativePath, required String viPath}) {
    if (relativePath != null) {
      final candidate = resolveViPath(viPath, relativePath);
      if (candidate != null && File(candidate).existsSync()) return candidate;
    }
    return fileOf(qualifiedName);
  }
}

/// A library item's URL resolved as LabVIEW does: relative to the library file taken as a
/// directory, so `../X.vi` is the file's sibling; null for a URL that starts at a LabVIEW
/// directory such as `/<vilib>/`, or that names no path the platform, Windows when [windows], can
/// hold, such as one with `?` on Windows.
String? resolveLibraryUrl(String libraryPath, String url, {bool? windows}) =>
    url.startsWith('/') ? null : _resolve(libraryPath, url.split('/'), windows);

/// A path record's components resolved from the VI at [viPath]: a leading empty component
/// starts at the VI's file, and each further empty component climbs a directory; null when they
/// name no path the platform, Windows when [windows], can hold.
String? resolveViPath(String viPath, List<String> components, {bool? windows}) =>
    _resolve(viPath, [for (final component in components) component.isEmpty ? '..' : component], windows);

String? _resolve(String base, List<String> segments, bool? windows) {
  try {
    return Uri.directory(base, windows: windows).resolveUri(Uri(pathSegments: segments)).toFilePath(windows: windows);
  } on UnsupportedError {
    return null;
  }
}

String _normal(String path) {
  try {
    return Uri.file(path).normalizePath().toFilePath();
  } on UnsupportedError {
    return path;
  }
}

String _fileName(String path) => path.substring(path.lastIndexOf(RegExp(r'[/\\]')) + 1);

/// The LabVIEW directories an absolute URL starts at, as `/<vilib>/…`.
enum LvSymbolicRoot {
  vilib('<vilib>'),
  userlib('<userlib>'),
  resource('<resource>'),
  instrlib('<instrlib>'),
  menus('<menus>'),
  helpdir('<helpdir>');

  const LvSymbolicRoot(this.text);
  final String text;
}

/// Where an item's URL puts its file.
sealed class LvLocation {
  const LvLocation();
}

/// A file of its own on disk.
final class LvOnDisk extends LvLocation {
  const LvOnDisk(this.path);
  final String path;
}

/// A file inside another: a VI library (`.llb`), or a class whose private data control it embeds.
final class LvInContainer extends LvLocation {
  const LvInContainer(this.container, this.inner);
  final String container;
  final List<String> inner;
}

/// A file under a LabVIEW directory, which only an installation holds.
final class LvUnderSymbolicRoot extends LvLocation {
  const LvUnderSymbolicRoot(this.root, this.components);
  final LvSymbolicRoot root;
  final List<String> components;
}

/// Where [item], an item of the file at [ownerPath], is; null for an item without a URL or with
/// one that names no path this platform can hold.
LvLocation? lvLocate(String ownerPath, LvItem item) {
  final url = item.url;
  if (url == null) return null;
  final components = url.split('/');
  if (url.startsWith('/')) {
    final root = LvSymbolicRoot.values.where((r) => r.text == components[1]).firstOrNull;
    if (root == null) throw FormatException('a URL at an unknown root: $url');
    return LvUnderSymbolicRoot(root, components.sublist(2));
  }
  if (item.type == LvItemType.classPrivateData) return LvInContainer(ownerPath, components);
  for (var i = 0; i < components.length - 1; i++) {
    if (components[i].toLowerCase().endsWith('.llb')) {
      final container = resolveLibraryUrl(ownerPath, components.take(i + 1).join('/'));
      return container == null ? null : LvInContainer(container, components.sublist(i + 1));
    }
  }
  final path = resolveLibraryUrl(ownerPath, url);
  return path == null ? null : LvOnDisk(path);
}
