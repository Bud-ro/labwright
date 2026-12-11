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
  /// is named by its file name, and a member by its owner's name and then its own.
  factory LvProjectIndex.of(Map<String, LvLibraryFile> libraries, {List<String> unreadable = const []}) {
    final owned = <String>{};
    final members = <String, Map<String, String>>{};
    for (final MapEntry(key: path, value: library) in libraries.entries) {
      final byName = members[path] = {};
      for (final item in library.items) {
        final file = item.url == null || item.type.isReference ? null : resolveLibraryUrl(path, item.url!);
        if (file == null) continue;
        byName[item.name] = file;
        if (item.type.isLibrary) owned.add(file);
      }
    }
    final topLevel = {
      for (final MapEntry(key: path, value: library) in libraries.entries)
        if (!owned.contains(path)) library.fileName: path,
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
        libraries[entity.path] = LvLibraryFile.parse(entity.readAsStringSync(), fileName: entity.uri.pathSegments.last);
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
      if (File(candidate).existsSync()) return candidate;
    }
    return fileOf(qualifiedName);
  }
}

/// A library item's URL resolved as LabVIEW does: relative to the library file taken as a
/// directory, so `../X.vi` is the file's sibling; null for a URL that starts at a LabVIEW
/// directory such as `/<vilib>/`.
String? resolveLibraryUrl(String libraryPath, String url) =>
    url.startsWith('/') ? null : Uri.directory(libraryPath).resolveUri(Uri(pathSegments: url.split('/'))).toFilePath();

/// A path record's components resolved from the VI at [viPath]: a leading empty component
/// starts at the VI's file, and each further empty component climbs a directory.
String resolveViPath(String viPath, List<String> components) =>
    Uri.directory(
          viPath,
        )
        .resolveUri(Uri(pathSegments: [for (final component in components) component.isEmpty ? '..' : component]))
        .toFilePath();
