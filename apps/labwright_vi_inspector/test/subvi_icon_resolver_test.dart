import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_project/labwright_project.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/subvi_icon_resolver.dart';

import '../../../tool/corpus.dart';

final File _iconViFile = File(
  '${corpusVi.path}/vi-corpus/sources/vipm-io__caraya/src/classes/Test/'
  'Define Test.vi',
);

void main() {
  test('the pens of a class a VI wires are read from the class file', () {
    final dir = '${corpusVi.path}/vi-corpus/sources/PRIrvin__XY-Utilities/src';
    final vi = '$dir/User/User (single).vi';
    final doc = LwDocument.parse(File(vi).readAsBytesSync());
    addTearDown(doc.release);
    final wanted = classPensWantedOf(DiagramScene.of(doc));
    const name = 'User.lvclass';
    expect(wanted, contains(name));
    final pens = resolveClassPens(vi, wanted)[name]!;
    final file = LvLibraryFile.parse(
      File('$dir/User/User.lvclass').readAsBytesSync(),
    );
    for (final (pen, known) in [
      (pens.core, LvKnownProperty.coreWirePen),
      (pens.edge, LvKnownProperty.edgeWirePen),
    ]) {
      final stored = file.value(known)!;
      expect(
        [pen.foreground, pen.background, ...pen.pattern],
        [stored.foreground, stored.background, ...stored.fillPattern],
      );
    }
  }, tags: 'corpus');

  test('decodeViFileIcon reads an icon without inflating heaps', () {
    final icon = decodeViFileIcon(_iconViFile.path);
    expect(icon, isNotNull);
    expect(icon!.depth, LwIconDepth.eight);
  }, tags: 'corpus');

  test('linker paths resolve targets directly — no directory search', () {
    final vi = File(
      '${corpusVi.path}/vi-corpus/sources/picotech__picosdk-ni-labview-examples/ps2000a/'
      'PicoScope2000aExampleStreamingMSO.vi',
    );
    final sw = Stopwatch()..start();
    final icons = resolveSubViIcons(vi.path, {
      'PicoScope2000aOpen.vi',
      'PicoScope2000aClose.vi',
      'Nonexistent Anywhere.vi',
    });
    sw.stop();
    expect(
      icons.keys,
      containsAll(['PicoScope2000aOpen.vi', 'PicoScope2000aClose.vi']),
    );
    expect(icons.keys, isNot(contains('Nonexistent Anywhere.vi')));
  }, tags: 'corpus');

  test('ring search finds a target with no linker path, nearest first', () {
    final vi = _iconViFile;
    final root = Directory.systemTemp.createTempSync('subvi_resolve_');
    addTearDown(() => root.deleteSync(recursive: true));
    final proj = Directory('${root.path}/proj/sub')
      ..createSync(recursive: true);
    File('${root.path}/proj/Project.lvproj').writeAsStringSync('');
    final caller = File('${proj.path}/Caller.vi')..writeAsBytesSync([0]);
    File('${proj.path}/Near.vi').writeAsBytesSync(vi.readAsBytesSync());
    final sibling = Directory('${root.path}/proj/lib')
      ..createSync(recursive: true);
    File('${sibling.path}/Far.vi').writeAsBytesSync(vi.readAsBytesSync());
    final icons = resolveSubViIcons(caller.path, {
      'Near.vi',
      'Far.vi',
      'Nowhere.vi',
    });
    expect(icons.keys, containsAll(['Near.vi', 'Far.vi']));
    expect(icons.keys, isNot(contains('Nowhere.vi')));
  }, tags: 'corpus');

  test(
    'an empty wanted set resolves to an empty map without touching disk',
    () {
      expect(resolveSubViIcons('/nonexistent/x.vi', const {}), isEmpty);
    },
  );

  test(
    'a library member resolves through its link, by path or by qualified name',
    () {
      final caller = File(
        '${corpusVi.path}/vi-corpus/sources/rfporter__Modbus-Master/Examples/MB_Master Comm Tester.vi',
      );
      final icons = resolveSubViIcons(caller.path, {
        'Read Coils.vi',
        'Clear Errors.vi',
      });
      expect(icons.keys, [
        'Read Coils.vi',
      ], reason: 'Clear Errors.vi lives in <vilib>');
    },
    tags: 'corpus',
  );

  test(
    'a library member that its qualified name does not find resolves to no file of its name outside the library',
    () {
      final root = Directory.systemTemp.createTempSync('qualified');
      addTearDown(() => root.deleteSync(recursive: true));
      final caller = File('${root.path}/caller.png')
        ..writeAsBytesSync(
          File(
            '${corpusVi.path}/vi-snippets/stackoverflow/70680356_I1bC9.png',
          ).readAsBytesSync(),
        );
      File(
        '${root.path}/Read.vi',
      ).writeAsBytesSync(_iconViFile.readAsBytesSync());
      expect(resolveSubViIcons(caller.path, {'Read.vi'}), isEmpty);
    },
    tags: 'corpus',
  );

  test(
    'the search root is the topmost directory within reach that holds a project or library, else the file\'s own',
    () {
      final root = Directory.systemTemp.createTempSync('climb');
      addTearDown(() => root.deleteSync(recursive: true));
      final caller = Directory('${root.path}/home/me/a/b/c/d/e')
        ..createSync(recursive: true);
      String rootOf(String dir) =>
          subViSearchRoot(dir, home: '${root.path}/home/me').path;
      expect(rootOf(caller.path), caller.path);
      File('${root.path}/home/me/a/b/c/Lib.lvlib').writeAsStringSync('');
      expect(rootOf(caller.path), '${root.path}/home/me/a/b/c');
      File('${root.path}/home/me/a/b/Project.lvproj').writeAsStringSync('');
      expect(rootOf(caller.path), '${root.path}/home/me/a/b');
      File('${root.path}/home/me/a/Far.lvproj').writeAsStringSync('');
      expect(rootOf(caller.path), '${root.path}/home/me/a');
      File('${root.path}/home/me/Home.lvproj').writeAsStringSync('');
      expect(rootOf(caller.path), '${root.path}/home/me/a');
      expect(
        rootOf('${root.path}/home/me/a/b/c/d/e'),
        '${root.path}/home/me/a',
      );
      final deep = Directory('${caller.path}/f')..createSync();
      expect(rootOf(deep.path), '${root.path}/home/me/a/b');
      expect(subViSearchRoot('/', home: '/nowhere').path, '/');
    },
  );

  test('the ring search visits at most its directory budget', () {
    final root = Directory.systemTemp.createTempSync('ring');
    addTearDown(() => root.deleteSync(recursive: true));
    final caller = Directory('${root.path}/caller')..createSync();
    File('${root.path}/Project.lvproj').writeAsStringSync('');
    final vi = File('${caller.path}/Caller.vi')
      ..writeAsBytesSync(_iconViFile.readAsBytesSync());
    var dir = root;
    for (var depth = 0; depth < 40; depth++) {
      dir = Directory('${dir.path}/d$depth')..createSync();
    }
    File(
      '${dir.path}/Deep Target.vi',
    ).writeAsBytesSync(_iconViFile.readAsBytesSync());
    expect(
      resolveSubViIcons(vi.path, {'Deep Target.vi'}, directoryBudget: 20),
      isEmpty,
    );
    expect(
      resolveSubViIcons(vi.path, {'Deep Target.vi'}, directoryBudget: 100).keys,
      ['Deep Target.vi'],
    );
  }, tags: 'corpus');
}
