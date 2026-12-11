import 'dart:io';

import 'package:labwright_project/labwright_project.dart'
    show LvProjectIndex, kLvProjectScanDirectoryBudget, resolveViPath;
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';
import 'vi_icon.dart';

/// The icons of the sub-VIs named in [wanted], by file name, read from the files the VI at
/// [viPath] links to: each link's path record from the VI's directory, else its library-qualified
/// name through the library files under the directory [levelsUp] above the VI, else the file of
/// that name nearest the VI within those directories.
const int kSubViLevelsUp = 4;

Map<String, ViIcon> resolveSubViIcons(
  String viPath,
  Set<String> wanted, {
  int levelsUp = kSubViLevelsUp,
  int directoryBudget = kLvProjectScanDirectoryBudget,
}) {
  final out = <String, ViIcon>{};
  if (wanted.isEmpty) return out;
  final remaining = {for (final name in wanted) name.toLowerCase(): name};
  final callerDir = File(viPath).parent.path;
  final root = subViSearchRoot(callerDir, levelsUp);

  final byQualifiedName = <List<String>>[];
  RsrcDocument? doc;
  try {
    doc = RsrcDocument.parse(File(viPath).readAsBytesSync());
  } catch (_) {}
  if (doc != null) {
    final linkPaths = doc.linkPaths;
    final pathsOf = <int, List<int>>{};
    for (var p = 0; p < linkPaths.length; p++) {
      (pathsOf[linkPaths.link(p)] ??= []).add(p);
    }
    for (var link = 0; link < doc.links.length; link++) {
      final qualifiedName = doc.linkName(link);
      final fileName = qualifiedName.lastOrNull;
      final name = fileName == null ? null : remaining[fileName.toLowerCase()];
      if (name == null) continue;
      final paths = pathsOf[link] ?? const <int>[];
      ViIcon? icon;
      for (final path in paths) {
        if (linkPaths.base(path) != LwPathBase.relative.value) continue;
        final file = resolveViPath(viPath, [
          for (
            var t = linkPaths.partsFirst(path);
            t < linkPaths.partsFirst(path) + linkPaths.partsCount(path);
            t++
          )
            doc.text(doc.derivedTexts.text(t)),
        ]);
        icon = file == null ? null : decodeViFileIcon(file);
        if (icon != null) break;
      }
      if (icon != null) {
        out[name] = icon;
        remaining.remove(fileName!.toLowerCase());
        continue;
      }
      if (paths.any((path) => linkPaths.inViLib(path) != 0)) {
        remaining.remove(fileName!.toLowerCase());
        continue;
      }
      if (qualifiedName.length > 1) byQualifiedName.add(qualifiedName);
    }
    doc.dispose();
  }
  if (byQualifiedName.isNotEmpty) {
    final index = LvProjectIndex.scan(
      root,
      directoryBudget: directoryBudget,
      skipHidden: true,
    );
    for (final qualifiedName in byQualifiedName) {
      final fileName = qualifiedName.last.toLowerCase();
      final name = remaining[fileName];
      if (name == null) continue;
      final file = index.fileOf(qualifiedName);
      final icon = file == null ? null : decodeViFileIcon(file);
      if (icon != null) {
        out[name] = icon;
        remaining.remove(fileName);
      }
    }
  }

  var ring = Directory(callerDir);
  String? searched;
  var budget = directoryBudget;
  while (remaining.isNotEmpty && budget > 0) {
    budget -= _searchRing(ring.path, searched, remaining, out, budget);
    if (ring.path == root.path) break;
    searched = ring.path;
    ring = ring.parent;
  }
  return out;
}

/// The directory [levelsUp] above [callerDir], stopping short of [home] (the user's home
/// directory unless given) and the filesystem root, which a search must never walk.
Directory subViSearchRoot(String callerDir, int levelsUp, {String? home}) {
  home ??= Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  var root = Directory(callerDir);
  for (var up = 0; up < levelsUp; up++) {
    final parent = root.parent;
    if (parent.path == home || parent.parent.path == parent.path) break;
    root = parent;
  }
  return root;
}

/// Searches [root] for the files [remaining] names, skipping the subtree [exclude] already
/// searched, visiting at most [budget] directories; the number visited.
int _searchRing(
  String root,
  String? exclude,
  Map<String, String> remaining,
  Map<String, ViIcon> out,
  int budget,
) {
  final stack = <String>[root];
  var visited = 0;
  while (stack.isNotEmpty && remaining.isNotEmpty && visited < budget) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(stack.removeLast()).listSync(followLinks: false);
    } catch (_) {
      continue;
    }
    visited++;
    for (final entity in entries) {
      if (entity is Directory) {
        final name = entity.uri.pathSegments.lastWhere(
          (s) => s.isNotEmpty,
          orElse: () => '',
        );
        if (entity.path != exclude && !name.startsWith('.'))
          stack.add(entity.path);
      } else if (entity is File) {
        final fileName = entity.uri.pathSegments.isEmpty
            ? ''
            : entity.uri.pathSegments.last.toLowerCase();
        final name = remaining[fileName];
        if (name == null) continue;
        final icon = decodeViFileIcon(entity.path);
        if (icon != null) out[name] = icon;
        remaining.remove(fileName);
      }
    }
  }
  return visited;
}

ViIcon? decodeViFileIcon(String path) {
  try {
    final doc = RsrcDocument.parse(File(path).readAsBytesSync());
    final icon = bestIcon(doc);
    doc.dispose();
    return icon;
  } catch (_) {
    return null;
  }
}

const List<String> _viFileSuffixes = ['.vi', '.vim'];

bool _isViFileName(String name) {
  final lower = name.toLowerCase();
  return _viFileSuffixes.any(lower.endsWith);
}

Set<String> subViWantedNamesOf(RsrcDocument doc) {
  final nodes = doc.nodes;
  final objects = doc.objects;
  return {
    for (var n = 0; n < nodes.length; n++)
      if (nodes.kind(n) == LwNodeKind.subVi.value) ...[
        if (doc.text(objects.label(nodes.object(n))).trim() case final label
            when _isViFileName(label))
          label,
        if (nodes.what(n) != lwNone)
          if (doc.linkName(nodes.what(n)).lastOrNull case final name?
              when _isViFileName(name))
            name,
      ],
  };
}
