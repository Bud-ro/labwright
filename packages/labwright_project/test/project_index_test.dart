import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_project/labwright_project.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:test/test.dart';

const _lvlib = '''﻿<?xml version='1.0' encoding='UTF-8'?>
<Library LVVersion="12008004">
\t<Property Name="NI.Lib.Version" Type="Str">1.0.0.0</Property>
\t<Item Name="API" Type="Folder">
\t\t<Item Name="Read Coils.vi" Type="VI" URL="../MB_Master/Read Coils.vi"/>
\t</Item>
\t<Item Name="MB_ADU.lvclass" Type="LVClass" URL="../MB_ADU/MB_ADU.lvclass"/>
\t<Item Name="Sine.vi" Type="VI" URL="/&lt;vilib&gt;/Sine.vi"/>
</Library>
''';

const _lvclass = '''﻿<?xml version='1.0' encoding='UTF-8'?>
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

LvLibraryFile _parse(String text) => LvLibraryFile.parse(utf8.encode(text));

void main() {
  test('flattened text carries six bits per character, the last padded with zero bits', () {
    expect(lvFlattenedTextBytes('!!!!'), [0, 0, 0]);
    expect(lvFlattenedTextBytes('`\n`\r\n`\n`'), [0xff, 0xff, 0xff], reason: 'line breaks are ignored');
    const text = r')!#!!!!!!!)!"1!&!!!-!%!!!@````]!!!!"!!%!!!!%5F.31Q!!!!!';
    expect(lvFlattenedTextBytes(text), _byteArray);
    expect(lvFlattenedText(_byteArray), text);
  });

  test('a flattened variant accounts for its version, types, top-level types, data and attributes', () {
    final variant = LvVariant.parse(_byteArray);
    expect(
      [variant.version.text, variant.topTypes, variant.byteArray],
      [
        '20008000',
        [1],
        [0x52, 0x53, 0x52, 0x43],
      ],
    );
    expect(LvVariant.byteArray(const LvVersion(0x20008000), variant.byteArray!).toBytes(), _byteArray);
    Uint8List changed(int at, int value) => Uint8List.fromList(_byteArray)..[at] = value;
    expect(() => LvVariant.parse(changed(28, 2)), throwsFormatException, reason: 'a top-level type out of range');
    expect(() => LvVariant.parse(changed(39, 1)), throwsFormatException, reason: 'an attribute');
    expect(() => LvVariant.parse(Uint8List.sublistView(_byteArray, 0, 20)), throwsFormatException);
    expect(LvVariant.parse(changed(32, 3)).byteArray, isNull, reason: 'data that is not one counted array');
    final long = Uint8List.fromList([..._byteArray.sublist(0, 27), 0x80, 0, 0, 1, ..._byteArray.sublist(29)]);
    expect(() => LvVariant.parse(long), throwsFormatException, reason: 'a packed word in its long form');
  });

  test('versions, paths, references and scalar properties read and write their text', () {
    const version = LvVersion(0x09018011);
    expect((version.major, version.minor, version.patch, version.text), (9, 0, 1, '9018011'));
    expect(LvVersion.parse('8608001').major, 8);
    expect(() => LvVersion.parse('08608001'), throwsFormatException);
    for (final text in ['/C/Program Files/x', '../Builds', '', 'vi.lib', '/']) {
      expect(LvPath.parse(text).text, text);
    }
    expect(
      [LvPath.parse('/C/x').absolute, LvPath.parse('/C/x').components],
      [
        true,
        ['C', 'x'],
      ],
    );
    expect(LvItemRef.parse('/My Computer/a.vi').names, ['My Computer', 'a.vi']);
    expect(LvItemRef.parse('').text, '');
    expect(() => LvItemRef.parse('a.vi'), throwsFormatException);
    expect(LvProperty.of('P', LvPropertyType.integer, -3).text, '-3');
    expect(const LvProperty('P', 'Bool', 'true').value, true);
    for (final (type, text) in [('Bool', 'True'), ('Int', '01'), ('UInt', '-1'), ('Gizmo', '1')]) {
      expect(() => LvProperty('P', type, text).value, throwsFormatException, reason: '$type $text');
    }
  });

  test('a library file reads its tree and properties and writes them in LabVIEW\'s form', () {
    final library = _parse(_lvlib);
    expect(
      (library.kind, library.version.text),
      (LvLibraryKind.library, '12008004'),
    );
    expect(library.value(LvKnownProperty.libVersion), '1.0.0.0');
    expect(
      [for (final (:path, :item) in library.descendants) '${path.join('.')} ${item.name} ${item.type.name}'],
      [
        '0 API folder',
        '0.0 Read Coils.vi vi',
        '1 MB_ADU.lvclass lvClass',
        '2 Sine.vi vi',
      ],
    );
    expect(library.toBytes(), utf8.encode(_lvlib));
    expect(_parse(_lvclass.replaceAll('\n', '\r\n').replaceAll('\t', '  ')).toBytes(), utf8.encode(_lvclass));
    final lvClass = _parse(_lvclass);
    expect(lvClass.value(LvKnownProperty.flattenedPrivateDataCtl)!.bytes, [0x52, 0x53, 0x52, 0x43]);
    expect(lvClass.value(LvKnownProperty.classItemMethodScope, at: [2]), 1);
    final odd = _parse('<XNode LVVersion="17008000"><Item Name="A" Type="Gizmo"/></XNode>');
    expect((odd.items.single.type, odd.items.single.typeName), (LvItemType.unknown, 'Gizmo'));
    expect(odd.toBytes().take(3), [0xef, 0xbb, 0xbf]);
    for (final bad in [
      '<Library LVVersion="1"><Item Type="VI"/></Library>',
      '<Library LVVersion="1"><Thing/></Library>',
      '<Library LVVersion="1" Extra="x"/>',
      '<Project LVVersion="1"/>',
      '<Library LVVersion="1"><Property Name="a" Type="Str"><b/></Property></Library>',
      '<Other/>',
    ]) {
      expect(() => _parse(bad), throwsFormatException, reason: bad);
    }
  });

  test('an edit returns a new file: items by path, properties in the order LabVIEW keeps them', () {
    final library = _parse(_lvlib);
    final renamed = library.replaceItemAt(
      [0, 0],
      library.itemAt([0, 0]).copyWith(name: 'Read Inputs.vi', url: '../MB_Master/Read Inputs.vi'),
    );
    expect(renamed.toBytes(), utf8.encode(_lvlib.replaceAll('Read Coils', 'Read Inputs')));
    final added = library.insertItemAt([1], LvItem(name: 'New.vi', type: LvItemType.vi, url: 'New.vi'));
    expect([for (final item in added.items) item.name], ['API', 'New.vi', 'MB_ADU.lvclass', 'Sine.vi']);
    expect(
      [
        for (final item in added.removeItemAt([0]).items) item.name,
      ],
      ['New.vi', 'MB_ADU.lvclass', 'Sine.vi'],
    );
    final set = library
        .withValue(LvKnownProperty.allSourceOnly, true)
        .withProperty(LvProperty.of('NI.Lib.Description', LvPropertyType.string, 'a & b'))
        .withValue(LvKnownProperty.libItemScope, 2, at: [0, 0]);
    expect([for (final p in set.properties) p.name], ['NI.Lib.Description', 'NI.Lib.Version', 'NI.LV.All.SourceOnly']);
    expect(utf8.decode(set.toBytes()), contains('<Property Name="NI.Lib.Description" Type="Str">a &amp; b</Property>'));
    expect(set.value(LvKnownProperty.libItemScope, at: [0, 0]), 2);
    expect(set.withoutProperty('NI.Lib.Version').property('NI.Lib.Version'), isNull);
    final control = _parse(
      _lvclass,
    ).withValue(LvKnownProperty.flattenedPrivateDataCtl, LvRsrcFile(Uint8List.fromList([0x52, 0x53, 0x52, 0x43])));
    expect(LvVariant.parseText(control.properties.single.text).version, const LvVersion(0x20008000));
    expect(['b', 'B_', 'a1', 'a[1]', 'a[10]', 'A']..sort(lvComparePropertyNames), [
      'A',
      'a[1]',
      'a[10]',
      'a1',
      'b',
      'B_',
    ]);
  });

  test('a parent link, an icon, a wire pen, a class history and icon editor data read and write back', () {
    final pool = [0, 0, 0, 1, 0, 4, 0, 0, 0, 1, 0, 0];
    expect(LvTypePool(Uint8List.fromList(pool), const LvVersion(0x20008000)).bytes, pool);
    expect(() => LvTypePool(Uint8List.fromList([...pool, 0]), const LvVersion(0x20008000)), throwsFormatException);
    expect(
      () => LvTypePool(Uint8List.fromList([...pool.sublist(0, 10), 0, 1]), const LvVersion(0x20008000)),
      throwsFormatException,
    );
    expect(() => LvRsrcFile(Uint8List(4)), throwsFormatException);
    final link = LvClassLink(const [
      'Lib.lvlib',
      'Base.lvclass',
    ], Uint8List.fromList([0x50, 0x54, 0x48, 0x30, 0, 0, 0, 0, 0, 0, 0, 0]));
    final linkBytes = link.toBytes();
    expect(linkBytes.sublist(0, 6), [0, 0, 0, 2, 9, 0x4c]);
    expect(LvClassLink.parse(linkBytes).qualifiedName, link.qualifiedName);
    expect(() => LvClassLink.parse(Uint8List.fromList([...linkBytes, 0])), throwsFormatException);
    LvImage image(int depth, int pixelBytes, List<int> colors) => LvImage(
      depth: depth,
      image: Uint8List(pixelBytes)..[0] = 1,
      mask: Uint8List(128)..fillRange(0, 128, 0xff),
      colors: colors,
      bottom: 32,
      right: 32,
    );
    final palette = lwCatalog.iconPalettes.firstWhere((palette) => palette.depth == LwIconDepth.eight).colors;
    final icon = LvIcon(image(8, 1024, palette), image(1, 128, [0xffffff, 0]));
    final parsed = LvIcon.parse(icon.toBytes());
    expect(parsed.toBytes(), icon.toBytes());
    expect(parsed.color.argb().take(2), [0xffffffcc, 0xffffffff]);
    expect(parsed.monochrome.argb().take(9), [...List.filled(7, 0xffffffff), 0xff000000, 0xffffffff]);
    const pen = LvWirePen(foreground: 0x7f7f7f, background: 0, fillPattern: [1, 2, 3, 4, 5, 6, 7, 8], width: 3);
    final penBytes = pen.toBytes();
    expect(LvWirePen.parse(penBytes).copyWith(width: 1).width, 1);
    expect(LvWirePen.parse(penBytes).toBytes(), penBytes);
    expect(() => LvWirePen.parse(Uint8List.fromList([...penBytes, 0x20])), throwsFormatException);
    final history = LvGeneology.parse('<String>\r\r\n<Name></Name>\r\r\n<Val>!!%]</Val>\r\r\n</String>\r\r\n');
    expect(history.value, [0, 1, 0x3c]);
    expect(history.text, '<String><Name></Name><Val>!!%]</Val></String>');
    expect(() => LvGeneology.parse('<String><Val></Val></String>'), throwsFormatException);
    expect(LvIconEditorData.parse('48 57 0\n\n').bytes, [48, 57, 0]);
    expect(LvIconEditorData.parse('48 57 0\n\n').text, '48 57 0');
    expect(() => LvIconEditorData.parse('256'), throwsFormatException);
  });

  test('a settings file reads its sections and entries and writes them in one form', () {
    const text =
        '[ProjectWindow_Data]\r\nProjectExplorer.ClassicPosition[String] = "1,2,3,4"\r\n\r\n'
        '[AB_Cache_X]\r\nCache_Path[Path] Line0001 = "/C/Users/a"\r\nCache_Path[Path] Line0002 = "b.txt"\r\n';
    final ini = LvIniFile.parse(latin1.encode(text));
    expect(latin1.decode(ini.toBytes()), text.replaceAll('\r\n', '\n'));
    expect(ini.value('AB_Cache_X', 'Cache_Path[Path]'), '/C/Users/ab.txt');
    expect(ini.value('ProjectWindow_Data', 'ProjectExplorer.ClassicPosition[String]'), '1,2,3,4');
    const bare = '[My Computer]\nMy Computer="localhost"';
    expect(latin1.decode(LvIniFile.parse(latin1.encode(bare)).toBytes()), '[My Computer]\nMy Computer = "localhost"\n');
    expect(() => LvIniFile.parse(latin1.encode('stray')), throwsFormatException);
  });

  test('a library URL resolves from the library file taken as a directory, and an item is located', () {
    final p = Directory.current.path;
    expect(
      resolveLibraryUrl(_at('$p/lib/MB Master.lvlib'), '../MB_Master/Read Coils.vi'),
      _at('$p/lib/MB_Master/Read Coils.vi'),
    );
    expect(resolveLibraryUrl(_at('$p/a 50%/x#1.lvlib'), '../b%20c/y#2.vi'), _at('$p/a 50%/b%20c/y#2.vi'));
    expect(resolveLibraryUrl('/a/x.lvlib', '../b%20c/y#2?.vi', windows: false), '/a/b%20c/y#2?.vi');
    expect(resolveLibraryUrl(r'C:\a\x.lvlib', '../b%20c/y#2.vi', windows: true), r'C:\a\b%20c\y#2.vi');
    expect(resolveLibraryUrl(r'\\server\share\x.lvlib', '../y.vi', windows: true), r'\\server\share\y.vi');
    for (final name in ['y?.vi', 'y:.vi', 'y*.vi', 'y".vi', 'y<.vi', 'y|.vi']) {
      expect(resolveLibraryUrl(r'C:\a\x.lvlib', '../$name', windows: true), isNull, reason: name);
      expect(resolveViPath(r'C:\a\T.vi', ['', name], windows: true), isNull, reason: name);
      expect(resolveViPath('/a/T.vi', ['', name], windows: false), '/a/$name');
    }
    expect(resolveLibraryUrl(_at('$p/x.lvlib'), '/<vilib>/Sine.vi'), isNull);
    expect(
      resolveViPath(_at('$p/Examples/Tester.vi'), ['', '', 'MB_Master', 'Read Coils.vi']),
      _at('$p/MB_Master/Read Coils.vi'),
    );
    expect(resolveViPath(_at('$p/a%#/Tester.vi'), ['', 'b c%', 'Sub#.vi']), _at('$p/a%#/b c%/Sub#.vi'));
    final owner = _at('$p/x.lvproj');
    LvLocation? at(String url, [LvItemType type = LvItemType.vi]) =>
        lvLocate(owner, LvItem(name: 'n', type: type, url: url));
    expect((at('../a/b.vi')! as LvOnDisk).path, _at('$p/a/b.vi'));
    final contained = at('../a/x.llb/b.vi')! as LvInContainer;
    expect(
      [contained.container, contained.inner],
      [
        _at('$p/a/x.llb'),
        ['b.vi'],
      ],
    );
    expect((at('C.ctl', LvItemType.classPrivateData)! as LvInContainer).container, owner);
    final symbolic = at('/<vilib>/sound2/lvsound2.llb/x.vi')! as LvUnderSymbolicRoot;
    expect(
      [symbolic.root, symbolic.components],
      [
        LvSymbolicRoot.vilib,
        ['sound2', 'lvsound2.llb', 'x.vi'],
      ],
    );
    expect(() => at('/<nowhere>/x.vi'), throwsFormatException);
    expect(lvLocate(owner, LvItem(name: 'f', type: LvItemType.folder)), isNull);
    expect(at('../y?.vi'), Platform.isWindows ? isNull : isA<LvOnDisk>());
  });

  test('an index of parsed files names members through their owners, never through references', () {
    final index = LvProjectIndex.of({
      _at('/lib/MB Master.lvlib'): _parse(_lvlib),
      _at('/lib/MB_ADU/MB_ADU.lvclass'): _parse(_lvclass),
    });
    expect(index.fileOf(['MB Master.lvlib', 'API', 'Read Coils.vi']), isNull, reason: 'a folder adds nothing');
    expect(index.fileOf(['MB Master.lvlib', 'Read Coils.vi']), _at('/lib/MB_Master/Read Coils.vi'));
    expect(index.fileOf(['MB Master.lvlib', 'MB_ADU.lvclass', 'Read TX Data.vi']), _at('/lib/MB_ADU/Read TX Data.vi'));
    expect(index.fileOf(['MB Master.lvlib', 'Sine.vi']), isNull, reason: 'a member under a LabVIEW directory');
    expect(index.fileOf(['MB Master.lvlib', 'MB_ADU.lvclass', 'MB Master.lvlib:Read Coils.vi']), isNull);
    expect(index.fileOf(['MB_ADU.lvclass']), isNull, reason: 'the class is owned by the library');
    expect(index.fileOf(const []), isNull);
    final dotted = LvProjectIndex.of({
      _at('/lib/x/../MB Master.lvlib'): _parse(_lvlib),
      _at('/lib/./MB_ADU/MB_ADU.lvclass'): _parse(_lvclass),
    });
    expect(dotted.libraries.keys, [_at('/lib/MB Master.lvlib'), _at('/lib/MB_ADU/MB_ADU.lvclass')]);
    expect(dotted.fileOf(['MB_ADU.lvclass']), isNull, reason: 'the class is owned whatever the spelling of its path');
    final cycle = LvProjectIndex.of({
      _at('/a/A.lvlib'): _parse(
        '<Library LVVersion="1"><Item Name="B.lvlib" Type="Library" URL="../B.lvlib"/></Library>',
      ),
      _at('/a/B.lvlib'): _parse(
        '<Library LVVersion="1"><Item Name="A.lvlib" Type="Library" URL="../A.lvlib"/></Library>',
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

  test('a scan indexes the files under a directory, lists the unreadable ones and resolves link entries', () {
    final root = Directory.systemTemp.createTempSync('lv_project');
    addTearDown(() => root.deleteSync(recursive: true));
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
    expect(lvWalkProjectFiles(root), hasLength(31));
    expect(lvWalkProjectFiles(root, skipHidden: true).map((f) => f.uri.pathSegments.last), isNot(contains('h.lvlib')));
    expect(lvWalkProjectFiles(root, directoryBudget: 5, skipHidden: true).length, 4);
    expect(LvProjectIndex.scan(root, directoryBudget: 5, skipHidden: true).libraries, hasLength(4));
  });
}

/// [path] spelled as this platform spells it.
String _at(String path) => Uri.file(path.replaceAll('\\', '/')).toFilePath();
