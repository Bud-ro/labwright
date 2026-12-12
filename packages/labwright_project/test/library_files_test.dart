@Tags(['corpus'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_project/labwright_project.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:test/test.dart';

import '../../../tool/corpus.dart';

/// Item types that name a member file a library owns, as opposed to a document or a binary it
/// ships alongside; a class's private data control is embedded in the class file itself.
const kLvMemberItemTypes = {
  LvItemType.vi,
  LvItemType.lvClass,
  LvItemType.library,
  LvItemType.xControl,
  LvItemType.propertyDefinition,
};

/// `Bin` properties whose bytes flatten something other than a byte array.
const kBinPropertiesNotByteArrays = {'EndevoGOOP_PlugIns', 'Serialized ACL'};

/// Class-instance refnum descriptors over the corpus VIs: the root `LabVIEW Object`, classes the
/// corpus holds, classes it does not, and descriptors naming nothing.
const kClassRefnumNames = (root: 259, indexed: 16805, elsewhere: 2497, unnamed: 0);

/// Class files that carry no private data control: interface classes.
const kClassesWithoutPrivateData = <String>{
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/SOLID-Dataflow-Template/IAction/IAction.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/SOLID-Dataflow-Template/IConfig/IConfig.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/SOLID-Dataflow-Template/IReference/IDMM.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/SOLID-Dataflow-Template/IReference/IRef.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/SOLID-Dataflow-Template/IResult/IResult.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/Template-Logger/IAction/IAction.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/Template-Logger/IConfig/IConfig.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/Template-Logger/ILogger/ILogger.lvclass',
  'vi-corpus/sources/SoftwareMinimalist__LabVIEW-SOLID-Examples/Template-Logger/IResult/IResult.lvclass',
};

const kLibraryMembersMissing = <String, int>{
  'vi-corpus/sources/JKISoftware__JKI-State-Machine/examples/3 Button Dialog/3 Button Dialog.lvproj': 1,
  'vi-corpus/sources/NEVSTOP-LAB__Communicable-State-Machine/.github/CSMHelper.lvproj': 2,
  'vi-corpus/sources/NEVSTOP-LAB__Communicable-State-Machine/.github/zzzz - CSM - Shortcut Menu Plug-In.lvproj': 1,
  'vi-corpus/sources/NEVSTOP-LAB__Communicable-State-Machine/testcases/CSM-New-Testcases.lvproj': 1,
  'vi-corpus/sources/NJKirchner__LabVIEW-Evaluation-Hands-On/Dimensions of Evaluation.lvproj': 2,
  'vi-corpus/sources/ThatsTheEnd__LabviewPipelineSampleProject/Source/LabVIEW/CICD/VIs/00_CICD.lvproj': 1,
  'vi-corpus/sources/chrylarson__LabVIEW-HMI/HMI.lvproj': 2,
  'vi-corpus/sources/dnattinger__GoCommando/_GoCommando/GoCommando.lvproj': 1,
  'vi-corpus/sources/ni__grpc-labview/build-it/LV Build/GRPCVIPMBuild.lvproj': 1,
  'vi-corpus/sources/ni__grpc-labview/tests/Deprecated/Tests.lvproj': 1,
  'vi-corpus/sources/opengds__OpenGDS/Open_GDS_Tools/OpenGDS_Relative.lvproj': 3,
  'vi-corpus/sources/opengds__OpenGDS/resource/Framework/Providers/Open_GDS/UML/UMLEditor.lvproj': 20,
};

void main() {
  final files =
      corpusVi.listSync(recursive: true).whereType<File>().where((f) => LvLibraryKind.ofPath(f.path) != null).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final parsed = {for (final file in files) file.path: LvLibraryFile.parse(file.readAsBytesSync())};
  Iterable<(LvLibraryFile, LvProperty)> everyProperty() sync* {
    for (final file in parsed.values) {
      for (final property in file.properties) {
        yield (file, property);
      }
      for (final (path: _, :item) in file.descendants) {
        for (final property in item.properties) {
          yield (file, property);
        }
      }
    }
  }

  test('every library, class, XControl, XNode and project file rewrites to the same model and a fixed point', () {
    final notFixed = <String>[];
    for (final MapEntry(key: path, value: model) in parsed.entries) {
      final written = model.toBytes();
      final again = LvLibraryFile.parse(written);
      if (_dump(again) != _dump(model) || !_same(again.toBytes(), written)) notFixed.add(path);
    }
    expect(notFixed, isEmpty);
  });

  test('every project settings and aliases file rewrites to the same sections and a fixed point', () {
    final ini = [
      for (final file in corpusVi.listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.lvlps') || file.path.endsWith('.aliases')) file,
    ];
    expect(ini, isNotEmpty);
    String dump(LvIniFile f) => [
      for (final s in f.sections) ['[${s.name}]', for (final e in s.entries) '${e.key}=${e.value}'].join('|'),
    ].join('/');
    expect([
      for (final file in ini)
        if (LvIniFile.parse(file.readAsBytesSync()) case final model)
          if (dump(LvIniFile.parse(model.toBytes())) != dump(model) ||
              !_same(LvIniFile.parse(model.toBytes()).toBytes(), model.toBytes()))
            file.path,
    ], isEmpty);
  });

  test('every item type, property type and URL root is a known one, and every member file exists', () {
    final missing = <String, int>{};
    final unknown = <String>{
      for (final (_, property) in everyProperty())
        if (property.type == null) property.typeName,
    };
    for (final MapEntry(key: path, value: library) in parsed.entries) {
      for (final (path: _, :item) in library.descendants) {
        if (item.type == LvItemType.unknown) unknown.add(item.typeName);
        if (!kLvMemberItemTypes.contains(item.type)) continue;
        final file = switch (lvLocate(path, item)) {
          LvOnDisk(:final path) => path,
          LvInContainer(:final container) when item.type != LvItemType.classPrivateData => container,
          _ => null,
        };
        if (file != null && FileSystemEntity.typeSync(file) == FileSystemEntityType.notFound) {
          missing.update(_relative(path), (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    expect(missing, kLibraryMembersMissing);
    expect(unknown, isEmpty);
  });

  test('every property value decodes by its type and its catalogue entry, and its payload survives re-encoding', () {
    final differ = <String>{};
    final notByteArrays = <String>{};
    for (final (file, property) in everyProperty()) {
      final type = property.type!;
      final value = property.value;
      if (_payload(type.decode(type.encode(value))) != _payload(value)) differ.add(property.name);
      if (LvKnownProperty.of(property.name) case final known?) {
        final typed = known.decode(property.text);
        if (_payload(known.decode(known.encode(typed, file.version))) != _payload(typed)) differ.add(property.name);
      }
      if (value is LvVariant) {
        expect(value.version, file.version, reason: property.name);
        if (value.byteArray == null) notByteArrays.add(property.name);
      }
    }
    expect(differ, isEmpty);
    expect(notByteArrays, kBinPropertiesNotByteArrays);
  });

  test('every class file carries a private data control that parses to one typedef cluster', () {
    final without = <String>{};
    for (final MapEntry(key: path, value: library) in parsed.entries) {
      if (library.kind != LvLibraryKind.lvClass) continue;
      final control = library.value(LvKnownProperty.flattenedPrivateDataCtl);
      if (control == null) {
        without.add(_relative(path));
        continue;
      }
      final doc = RsrcDocument.parse(control.bytes);
      final item = library.items.where((item) => item.type == LvItemType.classPrivateData).single;
      final fileName = File(path).uri.pathSegments.last;
      final own = [
        for (var row = 0; row < doc.types.length; row++)
          if (doc.types[row].shape == LwTypeShape.typeTypedef)
            if (_texts(doc, row) case [..., final owner, final name] when owner == fileName && name == item.name)
              doc.types.b(row),
      ];
      expect(own, isNotEmpty, reason: '$path: the typedef named ${item.name} under the class');
      expect(own.every((base) => doc.types.code(base) == LwTypeCode.cluster.code), isTrue, reason: path);
      final shapes = {for (final base in own) _memberCodes(doc, base).join(',')};
      expect(shapes, hasLength(1), reason: '$path: every copy of the private data agrees');
      doc.dispose();
    }
    expect(without, kClassesWithoutPrivateData);
  });

  test('every class-instance refnum in the corpus names a class the index can look up, or the root', () {
    final index = LvProjectIndex.scan(corpusVi);
    var root = 0, indexed = 0, elsewhere = 0, unnamed = 0;
    for (final file in corpusFiles(corpusVi, '.vi')) {
      if (!file.path.endsWith('.vi')) continue;
      final RsrcDocument doc;
      try {
        doc = RsrcDocument.parse(file.readAsBytesSync());
      } on Object {
        continue;
      }
      final types = doc.types;
      for (var row = 0; row < types.length; row++) {
        if (types.code(row) != LwTypeCode.refnum.code || types.a(row) != LwRefnumKind.classInstance.code) continue;
        final name = _texts(doc, row);
        if (name.isEmpty) {
          unnamed++;
        } else if (name.length == 1 && name.single == 'LabVIEW Object') {
          root++;
        } else if (index.fileOf(name) != null) {
          indexed++;
        } else {
          elsewhere++;
        }
      }
      doc.dispose();
    }
    expect((root: root, indexed: indexed, elsewhere: elsewhere, unnamed: unnamed), kClassRefnumNames);
  });

  test('the project index names every library member uniquely within its repository', () {
    final index = LvProjectIndex.scan(corpusVi);
    expect(index.libraries.length, parsed.values.where((f) => f.kind != LvLibraryKind.project).length);
    expect(index.unreadable, isEmpty);
    expect(
      index.fileOf(['MB Master.lvlib', 'Read Coils.vi']),
      endsWith('/rfporter__Modbus-Master/MB_Master/Read Coils.vi'),
    );
  });
}

List<String> _texts(RsrcDocument doc, int row) {
  final first = doc.types.textsFirst(row);
  return [
    for (var t = first; t < first + doc.types.textsCount(row); t++) doc.text(doc.texts.text(t)),
  ];
}

List<int> _memberCodes(RsrcDocument doc, int row) {
  final pools = doc.typePools;
  for (var p = 0; p < pools.length; p++) {
    final first = pools.typesFirst(p);
    if (row < first || row >= first + pools.typesCount(p) + pools.nestedCount(p)) continue;
    final words = doc.types.wordsFirst(row);
    return [
      for (var w = words; w < words + doc.types.wordsCount(row); w++) doc.types.code(first + doc.words.value(w)),
    ];
  }
  return const [];
}

String _relative(String path) {
  final root = '${corpusVi.path}/';
  final normalized = path.replaceAll(r'\', '/');
  return normalized.startsWith(root) ? normalized.substring(root.length) : normalized;
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _dump(LvLibraryFile file) {
  final out = StringBuffer('${file.kind.name} ${file.version.text}\n');
  void node(List<LvProperty> properties, List<LvItem> items, String indent) {
    for (final p in properties) {
      out.write('$indent${p.name}|${p.typeName}|${p.text}\n');
    }
    for (final item in items) {
      out.write('$indent${item.name}|${item.typeName}|${item.url}\n');
      node(item.properties, item.items, '$indent ');
    }
  }

  node(file.properties, file.items, '');
  return out.toString();
}

String _payload(Object value) => switch (value) {
  LvVariant() => '${value.version.text} ${value.types.join()} ${value.topTypes} ${value.data}',
  LvIcon() => '${value.images}',
  Uint8List() => '$value',
  LvWirePen() => '${value.toBytes()}',
  LvClassLink() => '${value.toBytes()}',
  LvGeneology() => '${value.name} ${value.value}',
  LvIconEditorData() => '${value.bytes}',
  LvPath() => value.text,
  LvItemRef() => value.text,
  _ => '$value',
};
