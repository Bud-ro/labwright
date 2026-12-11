import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_project/labwright_project.dart';
import 'package:test/test.dart';

const _lvlib = '''<?xml version='1.0' encoding='UTF-8'?>
<Library LVVersion="12008004">
\t<Property Name="NI.Lib.Version" Type="Str">1.0.0.0</Property>
\t<Item Name="API" Type="Folder">
\t\t<Item Name="Read Coils.vi" Type="VI" URL="../MB_Master/Read Coils.vi"/>
\t</Item>
\t<Item Name="MB_ADU.lvclass" Type="LVClass" URL="../MB_ADU/MB_ADU.lvclass"/>
\t<Item Name="Sine.vi" Type="VI" URL="/&lt;vilib&gt;/Sine.vi"/>
</Library>
''';

const _lvclass = '''<?xml version='1.0' encoding='UTF-8'?>
<LVClass LVVersion="20008000">
\t<Property Name="NI.LVClass.FlattenedPrivateDataCTL" Type="Bin">)!#!!!!!!!)!"1!&amp;!!!-!%!!!@````]!!!!"!!%!!!!%5F.31Q!!!!!</Property>
\t<Item Name="Parent Libraries" Type="Parent Libraries">
\t\t<Item Name="MB Master.lvlib:Read Coils.vi" Type="Parent" URL="../Read TX Data.vi"/>
\t</Item>
\t<Item Name="MB_ADU.ctl" Type="Class Private Data" URL="MB_ADU.ctl"/>
\t<Item Name="Read TX Data.vi" Type="VI" URL="../Read TX Data.vi">
\t\t<Property Name="NI.ClassItem.MethodScope" Type="UInt">1</Property>
\t</Item>
</LVClass>
''';

final _byteArray = Uint8List.fromList([
  ...[0x20, 0x00, 0x80, 0x00, 0, 0, 0, 2, 0, 5, 0, 5, 0, 0, 0x0c, 0, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0],
  ...[0, 1, 0, 1, 0, 0, 0, 4, 0x52, 0x53, 0x52, 0x43, 0, 0, 0, 0],
]);

void main() {
  test('flattened text carries six bits per character', () {
    expect(lvFlattenedTextBytes('!!!!'), [0, 0, 0]);
    expect(lvFlattenedTextBytes('````'), [0xff, 0xff, 0xff]);
    expect(lvFlattenedTextBytes('`\n`\r\n`\n`'), [0xff, 0xff, 0xff], reason: 'line breaks are ignored');
    expect(lvFlattenedTextBytes(r')!#!!!!!!!)!"1!&!!!-!%!!!@````]!!!!"!!%!!!!%5F.31Q!!!!!'), _byteArray);
  });

  test('a flattened byte array reads only when every fixed field and the length hold', () {
    expect(lvFlattenedByteArray(_byteArray), [0x52, 0x53, 0x52, 0x43]);
    Uint8List changed(int at, int value) => Uint8List.fromList(_byteArray)..[at] = value;
    expect(lvFlattenedByteArray(changed(0, 0x09)), [0x52, 0x53, 0x52, 0x43], reason: 'any version');
    expect(lvFlattenedByteArray(changed(7, 8)), isNull, reason: 'another type count');
    expect(lvFlattenedByteArray(changed(32, 5)), isNull, reason: 'a length past the end');
    expect(lvFlattenedByteArray(changed(32, 3)), isNull, reason: 'a length short of the trailer');
    expect(lvFlattenedByteArray(changed(39, 1)), isNull, reason: 'a nonzero trailer');
    expect(lvFlattenedByteArray(Uint8List.sublistView(_byteArray, 0, 20)), isNull);
  });

  test('a library file lists its items with their parents and properties', () {
    final library = LvLibraryFile.parse(_lvlib, fileName: 'MB Master.lvlib');
    expect(library.kind, LvLibraryKind.library);
    expect(
      {for (final MapEntry(:key, :value) in library.properties.entries) key: (value.type, value.text)},
      {
        'NI.Lib.Version': (LvPropertyType.string, '1.0.0.0'),
      },
    );
    expect(
      [for (final item in library.items) (item.name, item.type, item.url, item.parent)],
      [
        ('API', LvItemType.folder, null, null),
        ('Read Coils.vi', LvItemType.vi, '../MB_Master/Read Coils.vi', 0),
        ('MB_ADU.lvclass', LvItemType.lvClass, '../MB_ADU/MB_ADU.lvclass', null),
        ('Sine.vi', LvItemType.vi, '/<vilib>/Sine.vi', null),
      ],
    );
    final lvClass = LvLibraryFile.parse(_lvclass, fileName: 'MB_ADU.lvclass');
    expect(lvClass.privateDataControl, [0x52, 0x53, 0x52, 0x43]);
    expect(lvClass.items.last.properties['NI.ClassItem.MethodScope']?.type, LvPropertyType.unsignedInteger);
    expect(lvClass.properties.values.single.bytes, _byteArray);
    expect(LvLibraryFile.parse(_lvlib, fileName: 'x.lvlib').properties.values.single.bytes, isNull);
    final odd = LvLibraryFile.parse(
      '<XNode LVVersion="17008000"><Item Name="A" Type="Gizmo"><Property Name="P" Type="Blob">x</Property></Item></XNode>',
      fileName: 'n.xnode',
    );
    final item = odd.items.single;
    expect(
      (item.type, item.typeName, item.properties['P']?.type, item.properties['P']?.typeName),
      (
        LvItemType.unknown,
        'Gizmo',
        LvPropertyType.unknown,
        'Blob',
      ),
    );
    expect(() => LvLibraryFile.parse(_lvlib, fileName: 'x.lvclass'), throwsFormatException);
    expect(() => LvLibraryFile.parse(_lvlib, fileName: 'x.txt'), throwsFormatException);
    expect(
      () => LvLibraryFile.parse('<Library><Item Type="VI"/></Library>', fileName: 'x.lvlib'),
      throwsFormatException,
    );
  });

  test('a library URL resolves from the library file taken as a directory', () {
    final p = Directory.current.path;
    expect(
      resolveLibraryUrl(_at('$p/lib/MB Master.lvlib'), '../MB_Master/Read Coils.vi'),
      _at('$p/lib/MB_Master/Read Coils.vi'),
    );
    expect(
      resolveLibraryUrl(_at('$p/MB_ADU/MB_ADU.lvclass'), 'MB_ADU.ctl'),
      _at('$p/MB_ADU/MB_ADU.lvclass/MB_ADU.ctl'),
    );
    expect(resolveLibraryUrl(_at('$p/a 50%/x#1.lvlib'), '../b%20c/y#2?.vi'), _at('$p/a 50%/b%20c/y#2?.vi'));
    expect(resolveLibraryUrl(_at('$p/x.lvlib'), '/<vilib>/Sine.vi'), isNull);
    expect(
      resolveViPath(_at('$p/Examples/Tester.vi'), ['', '', 'MB_Master', 'Read Coils.vi']),
      _at('$p/MB_Master/Read Coils.vi'),
    );
    expect(resolveViPath(_at('$p/Tester.vi'), ['', 'Sub.vi']), _at('$p/Sub.vi'));
    expect(resolveViPath(_at('$p/a%#/Tester.vi'), ['', 'b c%', 'Sub#.vi']), _at('$p/a%#/b c%/Sub#.vi'));
  });

  test('an index of parsed files names members through their owners, never through references', () {
    final index = LvProjectIndex.of({
      _at('/lib/MB Master.lvlib'): LvLibraryFile.parse(_lvlib, fileName: 'MB Master.lvlib'),
      _at('/lib/MB_ADU/MB_ADU.lvclass'): LvLibraryFile.parse(_lvclass, fileName: 'MB_ADU.lvclass'),
    });
    expect(index.fileOf(['MB Master.lvlib', 'MB_ADU.lvclass', 'Read TX Data.vi']), _at('/lib/MB_ADU/Read TX Data.vi'));
    expect(index.fileOf(['MB Master.lvlib', 'Sine.vi']), isNull, reason: 'a member under a LabVIEW directory');
    expect(index.fileOf(['MB Master.lvlib', 'MB_ADU.lvclass', 'MB Master.lvlib:Read Coils.vi']), isNull);
    expect(index.fileOf(['MB_ADU.lvclass']), isNull, reason: 'the class is owned by the library');
    expect(index.fileOf(const []), isNull);
    final cycle = LvProjectIndex.of({
      _at('/a/A.lvlib'): LvLibraryFile.parse(
        '<Library><Item Name="B.lvlib" Type="Library" URL="../B.lvlib"/></Library>',
        fileName: 'A.lvlib',
      ),
      _at('/a/B.lvlib'): LvLibraryFile.parse(
        '<Library><Item Name="A.lvlib" Type="Library" URL="../A.lvlib"/></Library>',
        fileName: 'B.lvlib',
      ),
    });
    expect(
      [
        cycle.fileOf(['A.lvlib']),
        cycle.fileOf(['B.lvlib', 'A.lvlib']),
      ],
      [null, null],
    );
  });

  test('the index names every member by its owning libraries and resolves link entries', () {
    final root = Directory.systemTemp.createTempSync('lv_project');
    try {
      File(_at('${root.path}/lib/MB Master.lvlib'))
        ..createSync(recursive: true)
        ..writeAsStringSync(_lvlib);
      File(_at('${root.path}/lib/MB_ADU/MB_ADU.lvclass'))
        ..createSync(recursive: true)
        ..writeAsStringSync(_lvclass);
      File(_at('${root.path}/lib/Broken.lvlib')).writeAsStringSync('<Library><Item');
      File(_at('${root.path}/lib/MB_Master/Read Coils.vi')).createSync(recursive: true);
      final index = LvProjectIndex.scan(root);
      expect(index.libraries.length, 2);
      expect(index.unreadable, [_at('${root.path}/lib/Broken.lvlib')]);
      expect(index.fileOf(['MB Master.lvlib', 'Read Coils.vi']), _at('${root.path}/lib/MB_Master/Read Coils.vi'));
      expect(index.fileOf(['MB Master.lvlib', 'MB_ADU.lvclass']), _at('${root.path}/lib/MB_ADU/MB_ADU.lvclass'));
      expect(
        index.fileOf(['MB Master.lvlib', 'MB_ADU.lvclass', 'Read TX Data.vi']),
        _at('${root.path}/lib/MB_ADU/Read TX Data.vi'),
      );
      expect(index.fileOf(['MB_ADU.lvclass', 'Read TX Data.vi']), isNull, reason: 'the class is owned by the library');
      expect(
        index.fileOfLink(
          qualifiedName: const ['MB Master.lvlib', 'Read Coils.vi'],
          relativePath: const ['', '', 'MB_Master', 'Read Coils.vi'],
          viPath: _at('${root.path}/lib/Examples/Tester.vi'),
        ),
        _at('${root.path}/lib/MB_Master/Read Coils.vi'),
      );
      expect(
        index.fileOfLink(
          qualifiedName: const ['MB Master.lvlib', 'MB_ADU.lvclass', 'Read TX Data.vi'],
          relativePath: const ['', 'elsewhere', 'Read TX Data.vi'],
          viPath: _at('${root.path}/lib/Examples/Tester.vi'),
        ),
        _at('${root.path}/lib/MB_ADU/Read TX Data.vi'),
        reason: 'the relative path misses, the qualified name answers',
      );
      expect(index.fileOfLink(qualifiedName: const [], viPath: _at('${root.path}/x.vi')), isNull);
    } finally {
      root.deleteSync(recursive: true);
    }
  });
  test('a project walk skips hidden and unreadable directories and stops at its budget', () {
    final root = Directory.systemTemp.createTempSync('walk');
    addTearDown(() => root.deleteSync(recursive: true));
    var dir = root;
    for (var depth = 0; depth < 30; depth++) {
      dir = Directory('${dir.path}/d$depth')..createSync();
      File('${dir.path}/f$depth.lvlib').writeAsStringSync(_lvlib);
    }
    Directory('${root.path}/.hidden').createSync();
    File('${root.path}/.hidden/h.lvlib').writeAsStringSync(_lvlib);
    final all = lvWalkProjectFiles(root).map((f) => f.uri.pathSegments.last).toList();
    expect(all, hasLength(31));
    expect(lvWalkProjectFiles(root, skipHidden: true).map((f) => f.uri.pathSegments.last), isNot(contains('h.lvlib')));
    expect(lvWalkProjectFiles(root, directoryBudget: 5, skipHidden: true).length, 4);
    expect(LvProjectIndex.scan(root, directoryBudget: 5, skipHidden: true).libraries, hasLength(4));
    expect(LvProjectIndex.scan(root).libraries, hasLength(31));
  });
}

/// [path] spelled as this platform spells it.
String _at(String path) => Uri.file(path.replaceAll('\\', '/')).toFilePath();
