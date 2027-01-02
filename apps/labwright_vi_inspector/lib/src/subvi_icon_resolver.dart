import 'dart:io';
import 'package:labwright_project/labwright_project.dart'
    show
        LvKnownProperty,
        LvLibraryFile,
        LvProjectIndex,
        LvWirePen,
        kLvProjectScanDirectoryBudget,
        resolveViPath;
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'diagram_scene.dart';
import 'diagram_view.dart';
import 'vi_demo.dart';
import 'vi_icon.dart';

/// The most directories above a VI that the search for the files it links to climbs.
const int kSubViLevelsUp = 4;

/// The icons of the sub-VIs named in [wanted], by file name, read from the files the VI at
/// [viPath] links to: each link's path record from the VI's directory, else its library-qualified
/// name through the library files under [subViSearchRoot], else, for a VI in no library, the file
/// of that name nearest the VI within that directory.
Map<String, ViIcon> resolveSubViIcons(
  String viPath,
  Set<String> wanted, {
  int directoryBudget = kLvProjectScanDirectoryBudget,
}) {
  final out = <String, ViIcon>{};
  if (wanted.isEmpty) return out;
  final remaining = {for (final name in wanted) name.toLowerCase(): name};
  final callerDir = File(viPath).parent.path;
  final root = subViSearchRoot(callerDir);

  final byQualifiedName = <List<String>>[];
  LwDocument? doc;
  try {
    doc = LwDocument.parse(
      File(viPath).readAsBytesSync(),
      source: sourceOfName(viPath),
    );
  } catch (_) {}
  if (doc != null) {
    final model = doc.doc.vi;
    for (final list in [
      model?.links,
      model?.frontPanel.links,
      model?.blockDiagram.links,
      model?.dataSpaceLinks,
    ]) {
      for (final link in list ?? const <LwLink>[]) {
        final qualifiedName = link.name;
        final fileName = qualifiedName.lastOrNull;
        final name = fileName == null
            ? null
            : remaining[fileName.toLowerCase()];
        if (name == null) continue;
        final path = link.path;
        final file = path.kind == LwPathKind.relative
            ? resolveViPath(viPath, path.components)
            : null;
        final icon = file == null ? null : decodeViFileIcon(file);
        if (icon != null) {
          out[name] = icon;
          remaining.remove(fileName!.toLowerCase());
          continue;
        }
        if (path.base == LwPathBase.viLib ||
            link.viUse?.libraryPath.base == LwPathBase.viLib) {
          remaining.remove(fileName!.toLowerCase());
          continue;
        }
        if (qualifiedName.length > 1) byQualifiedName.add([...qualifiedName]);
      }
    }
    doc.release();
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
      if (icon != null) out[name] = icon;
      remaining.remove(fileName);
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

/// The topmost directory holding a project or library file among [callerDir] and the [kSubViLevelsUp]
/// directories above it, short of [home] (the user's home directory unless given) and the filesystem root,
/// which a search must never walk; [callerDir] where none holds one.
Directory subViSearchRoot(String callerDir, {String? home}) {
  home ??= Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  var dir = Directory(callerDir);
  var root = dir;
  for (var up = 0; ; up++) {
    if (_holdsProject(dir)) root = dir;
    final parent = dir.parent;
    if (up == kSubViLevelsUp ||
        parent.path == home ||
        parent.parent.path == parent.path) {
      return root;
    }
    dir = parent;
  }
}

const List<String> _projectSuffixes = [
  '.lvproj',
  '.lvlib',
  '.lvlibp',
  _classSuffix,
  '.xctl',
];

bool _holdsProject(Directory dir) {
  try {
    return dir
        .listSync(followLinks: false)
        .any(
          (e) =>
              e is File && _projectSuffixes.any(e.path.toLowerCase().endsWith),
        );
  } on FileSystemException {
    return false;
  }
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
  if (path.toLowerCase().endsWith(_classSuffix)) return _classIcon(path);
  try {
    final doc = LwDocument.parse(File(path).readAsBytesSync());
    try {
      final best = doc.doc.icons.lastOrNull;
      return best == null ? null : ViIcon.of(best);
    } finally {
      doc.release();
    }
  } catch (_) {
    return null;
  }
}

/// The color icon a LabVIEW class file at [path] stores, as a [ViIcon]; null where it stores none or does not read.
ViIcon? _classIcon(String path) {
  try {
    final image = LvLibraryFile.parse(
      File(path).readAsBytesSync(),
    ).value(LvKnownProperty.libIcon)?.color;
    if (image == null) return null;
    final depth = LwIconDepth.values
        .where((d) => d.value == image.depth)
        .firstOrNull;
    return depth == LwIconDepth.eight ? ViIcon(depth!, image.image) : null;
  } catch (_) {
    return null;
  }
}

const String _classSuffix = '.lvclass';

const List<String> _iconFileSuffixes = ['.vi', '.vim', '.ctl', _classSuffix];

bool _isIconFileName(String name) {
  final lower = name.toLowerCase();
  return _iconFileSuffixes.any(lower.endsWith);
}

/// The file name of the link whose target's icon the icon row [p] draws: the VI a call calls, or the type definition
/// or class of a control; null where the row names none.
String? iconRowFileName(LwPaint p) =>
    (p.object.subVi?.link ?? p.object.control?.link)?.name.lastOrNull;

Set<String> subViWantedNamesOf(DiagramScene scene) => {
  for (final o in scene.objects)
    if (o.isSubVi) ...[
      if (o.text.trim() case final label when _isIconFileName(label)) label,
      if (o.subViName case final name? when _isIconFileName(name)) name,
    ],
  for (final p in scene.paint)
    if (p.part == LwPaintPart.icon)
      if (iconRowFileName(p) case final name? when _isIconFileName(name)) name,
};

/// The icons of [byName], as [resolveSubViIcons] gives them, by the oid of each sub-VI call of [scene] that names one
/// and of each object an icon row of [scene] draws whose link names one.
Map<int, ViIcon> subViIconsByOid(
  DiagramScene scene,
  Map<String, ViIcon> byName,
) => {
  for (final object in scene.objects)
    if (object.isSubVi)
      if (byName[object.text.trim()] ?? byName[object.subViName]
          case final icon?)
        object.oid: icon,
  for (final p in scene.paint)
    if (p.part == LwPaintPart.icon)
      if ((byName[iconRowFileName(p)], scene.of(p.object)) case (
        final icon?,
        final object?,
      ))
        object.oid: icon,
};

/// The pens of the LabVIEW classes named in [wanted], qualified names joined with `:`, read from their class files
/// through the library files under [subViSearchRoot] of the VI at [viPath]; a class whose file is not found or stores
/// no pens is left out.
Map<String, BdClassPens> resolveClassPens(
  String viPath,
  Set<String> wanted, {
  int directoryBudget = kLvProjectScanDirectoryBudget,
}) {
  if (wanted.isEmpty) return const {};
  final index = LvProjectIndex.scan(
    subViSearchRoot(File(viPath).parent.path),
    directoryBudget: directoryBudget,
    skipHidden: true,
  );
  BdPen pen(LvWirePen p) => (
    foreground: p.foreground,
    background: p.background,
    pattern: p.fillPattern,
  );
  return {
    for (final name in wanted)
      if (index.libraries[index.fileOf(name.split(':'))] case final library?)
        if ((
              library.value(LvKnownProperty.coreWirePen),
              library.value(LvKnownProperty.edgeWirePen),
            )
            case (final core?, final edge?))
          name: (core: pen(core), edge: pen(edge)),
  };
}

/// The qualified names, joined with `:`, of the LabVIEW classes other than LabVIEW Object whose wires [scene] draws
/// with pens.
Set<String> classPensWantedOf(DiagramScene scene) => {
  for (final p in scene.paint)
    if (p.part == LwPaintPart.whole &&
        p.object.wire != null &&
        LwWireLook.of(p.icon) == LwWireLook.pens)
      if (bdWireClass(p.object)?.join(':') case final name?
          when name != kBdRootClass)
        name,
};
