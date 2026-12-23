import 'dart:io';

import 'package:labwright_project/labwright_project.dart' show LvKnownProperty, LvProjectIndex;
import 'package:labwright_vi_transpile/labwright_vi_transpile.dart';

void main(List<String> args) {
  final positional = args.where((argument) => !argument.startsWith('--')).toList();
  final options = {
    for (final argument in args.where((argument) => argument.startsWith('--')))
      argument.split('=').first: argument.contains('=') ? argument.split('=').last : '',
  };
  if (positional.isEmpty || positional.length > 2) {
    stderr.writeln('usage: dart run tool/generate.dart [--subvis=<dir>] [--errors=threaded] <input> [output.dart]');
    exit(64);
  }
  final input = File(positional.first);
  final name = input.uri.pathSegments.last;
  final stem = name.replaceAll(RegExp(r'\.\w+$'), '');
  final unit = _unitOf(input, '$stem.vi');
  if (unit == null) {
    stderr.writeln('$name: no block diagram heap with content');
    exit(1);
  }
  final subVis = options.containsKey('--subvis') ? Directory(options['--subvis']!) : null;
  final libraries = subVis == null || !subVis.existsSync() ? LvProjectIndex.of(const {}) : LvProjectIndex.scan(subVis);
  final byName = subVis == null ? const <String, File>{} : _index(subVis);
  final result = emitLvLibrary(
    unit,
    functionName: lvFieldName(stem),
    sourceNote: '$stem.vi',
    errorMode: options['--errors'] == 'threaded' ? LvErrorMode.threaded : LvErrorMode.exceptions,
    resolveSubVi: (callee) {
      final linked = switch ((callee.link, callee.caller.path)) {
        (final link?, final viPath?) => libraries.fileOfLink(
          qualifiedName: link.qualifiedName,
          relativePath: link.path?.base == LwPathBase.relative ? link.path!.components : null,
          viPath: viPath,
        ),
        _ => null,
      };
      final file = linked != null && File(linked).existsSync() ? File(linked) : byName[callee.fileName.toLowerCase()];
      return file == null ? null : _unitOf(file, callee.fileName);
    },
    resolveClass: (qualifiedName) {
      final path = libraries.fileOf(qualifiedName);
      if (path == null) return null;
      final control = libraries.libraries[path]?.value(LvKnownProperty.flattenedPrivateDataCtl);
      if (control == null) return null;
      final doc = LwDocument.parse(control.bytes);
      _classDocs.add(doc);
      return doc;
    },
  );
  for (final unit in _cache.values) {
    unit?.dispose();
  }
  for (final doc in _classDocs) {
    doc.dispose();
  }
  if (result.refusal case final refusal?) {
    stderr.writeln('$name: $refusal');
    exit(1);
  }
  if (positional.length == 2) {
    File(positional[1]).writeAsStringSync(result.source!);
  } else {
    stdout.write(result.source);
  }
}

final Map<String, LvViUnit?> _cache = <String, LvViUnit?>{};

final List<LwDocument> _classDocs = [];

LvViUnit? _unitOf(File file, String fileName) => _cache.putIfAbsent(
  file.path,
  () => LvViUnit.parse(
    file.readAsBytesSync(),
    fileName: fileName,
    path: file.path,
    png: file.path.toLowerCase().endsWith('.png'),
  ),
);

Map<String, File> _index(Directory root) {
  final found = <String, File>{};
  if (!root.existsSync()) return found;
  for (final entry in root.listSync(recursive: true)) {
    if (entry is! File || !entry.path.toLowerCase().endsWith('.vi')) continue;
    found.putIfAbsent(entry.uri.pathSegments.last.toLowerCase(), () => entry);
  }
  return found;
}
