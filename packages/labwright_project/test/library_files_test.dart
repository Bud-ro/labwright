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
  'vi-corpus/sources/NEVSTOP-LAB__Communicable-State-Machine/.github/zzzz - CSM - Shortcut Menu Plug-In.lvproj': 6,
  'vi-corpus/sources/NEVSTOP-LAB__Communicable-State-Machine/testcases/CSM-New-Testcases.lvproj': 9,
  'vi-corpus/sources/NJKirchner__LabVIEW-Evaluation-Hands-On/Dimensions of Evaluation.lvproj': 2,
  'vi-corpus/sources/ThatsTheEnd__LabviewPipelineSampleProject/Source/LabVIEW/CICD/VIs/00_CICD.lvproj': 1,
  'vi-corpus/sources/chrylarson__LabVIEW-HMI/HMI.lvproj': 2,
  'vi-corpus/sources/dnattinger__GoCommando/_GoCommando/GoCommando.lvproj': 1,
  'vi-corpus/sources/ni__grpc-labview/build-it/LV Build/GRPCVIPMBuild.lvproj': 1,
  'vi-corpus/sources/ni__grpc-labview/tests/Deprecated/Tests.lvproj': 1,
  'vi-corpus/sources/opengds__OpenGDS/Open_GDS_Tools/OpenGDS_Relative.lvproj': 53,
  'vi-corpus/sources/opengds__OpenGDS/resource/Framework/Providers/Open_GDS/UML/UMLEditor.lvproj': 20,
};

void main() {
  final files =
      corpusVi.listSync(recursive: true).whereType<File>().where((f) => LvLibraryKind.ofPath(f.path) != null).toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  test('every library, class, XControl, XNode and project file parses, and its member files exist', () {
    final missing = <String, int>{};
    final unknown = <String>{};
    for (final file in files) {
      final library = LvLibraryFile.parse(file.readAsStringSync(), fileName: file.uri.pathSegments.last);
      unknown.addAll([
        for (final property in [
          ...library.properties.values,
          for (final item in library.items) ...item.properties.values,
        ])
          if (property.type == LvPropertyType.unknown) property.typeName,
      ]);
      for (final item in library.items) {
        if (item.type == LvItemType.unknown) unknown.add(item.typeName);
        final url = item.url;
        if (url == null || !kLvMemberItemTypes.contains(item.type)) continue;
        if (resolveLibraryUrl(file.path, url) case final path? when !File(path).existsSync()) {
          final key = _relative(file.path);
          missing[key] = (missing[key] ?? 0) + 1;
        }
      }
    }
    expect(missing, kLibraryMembersMissing);
    expect(unknown, isEmpty);
  });

  test('every Bin property starts with the version that saved its file and most flatten a byte array', () {
    final notByteArrays = <String>{};
    for (final file in files) {
      final text = file.readAsStringSync();
      final library = LvLibraryFile.parse(text, fileName: file.uri.pathSegments.last);
      final version = int.parse(RegExp('LVVersion="([0-9A-Fa-f]+)"').firstMatch(text)!.group(1)!, radix: 16);
      for (final MapEntry(key: name, value: property) in <MapEntry<String, LvProperty>>[
        ...library.properties.entries,
        for (final item in library.items) ...item.properties.entries,
      ]) {
        final bytes = property.bytes;
        if (bytes == null) continue;
        expect(ByteData.sublistView(bytes).getUint32(0), version, reason: name);
        if (lvFlattenedByteArray(bytes) == null) notByteArrays.add(name);
      }
    }
    expect(notByteArrays, kBinPropertiesNotByteArrays);
  });

  test('every class file carries a private data control that parses to one typedef cluster', () {
    final without = <String>{};
    for (final file in files) {
      if (LvLibraryKind.ofPath(file.path) != LvLibraryKind.lvClass) continue;
      final library = LvLibraryFile.parse(file.readAsStringSync(), fileName: file.uri.pathSegments.last);
      final control = library.privateDataControl;
      if (control == null) {
        without.add(_relative(file.path));
        continue;
      }
      final doc = RsrcDocument.parse(control);
      final item = library.items.where((item) => item.type == LvItemType.classPrivateData).single;
      final own = [
        for (var row = 0; row < doc.types.length; row++)
          if (doc.types[row].shape == LwTypeShape.typeTypedef)
            if (_texts(doc, row) case [
              ...,
              final owner,
              final name,
            ] when owner == library.fileName && name == item.name)
              doc.types.b(row),
      ];
      expect(own, isNotEmpty, reason: '${file.path}: the typedef named ${item.name} under the class');
      expect(own.every((base) => doc.types.code(base) == LwTypeCodes.cluster), isTrue, reason: file.path);
      final shapes = {for (final base in own) _memberCodes(doc, base).join(',')};
      expect(shapes, hasLength(1), reason: '${file.path}: every copy of the private data agrees');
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
        if (types.code(row) != LwTypeCodes.refnum || types.a(row) != LwRefnumKinds.classInstance) continue;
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
    expect(index.libraries.length, files.where((f) => LvLibraryKind.ofPath(f.path) != LvLibraryKind.project).length);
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
