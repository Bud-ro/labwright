import 'dart:io';

const corpusEnvironment = 'LABWRIGHT_CORPUS';

Directory corpusRoot() {
  if (Platform.environment[corpusEnvironment] case final path?) return Directory(path);
  var dir = Directory.current;
  while (!File('${dir.path}/corpus/repos.json').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('no corpus/repos.json at or above ${Directory.current.path}');
    dir = parent;
  }
  return Directory('${dir.path}/corpus');
}

List<String> corpusViFiles() {
  final files = <String>[];
  void walk(Directory dir) {
    for (final entity in dir.listSync(followLinks: false)) {
      if (entity is Directory && !entity.path.endsWith('${Platform.pathSeparator}.git')) walk(entity);
      if (entity is File) files.add(entity.path);
    }
  }

  walk(Directory('${corpusRoot().resolveSymbolicLinksSync()}/vi'));
  return files..sort();
}
