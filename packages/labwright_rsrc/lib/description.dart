/// The description of the library's tables, read from the description file
/// (`native/rsrc/description/labwright_rsrc.json`) that the build tool writes from the declarations:
/// for programs that show any table's rows field by field, as an inspector does. A program that only
/// reads rows needs `package:labwright_rsrc/labwright_rsrc.dart` alone.
library;

import 'dart:io';
import 'dart:isolate';

import 'labwright_rsrc.dart';
import 'src/description_model.dart';

export 'src/description_model.dart'
    show LwCaseInfo, LwEnumInfo, LwFieldFlags, LwFieldInfo, LwFieldType, LwTableInfo, LwValueInfo, LwDescriptionModel;

const _fromPackage = '../../../native/rsrc/description/labwright_rsrc.json';
const _fromRepository = 'native/rsrc/description/labwright_rsrc.json';

File? _packaged() {
  try {
    final library = Isolate.resolvePackageUriSync(Uri.parse('package:labwright_rsrc/labwright_rsrc.dart'));
    return library == null ? null : File.fromUri(library.resolve(_fromPackage));
  } on UnsupportedError {
    return null;
  }
}

File? _inRepository() {
  for (var dir = Directory.current.absolute; dir.parent.path != dir.path; dir = dir.parent) {
    final file = File('${dir.path}/$_fromRepository');
    if (file.existsSync()) return file;
  }
  return null;
}

/// The description file of the library this package binds: beside the package's sources, else in
/// the repository that holds the working directory.
final LwDescriptionModel lwDescription = () {
  final file = [_packaged(), _inRepository()].firstWhere((f) => f != null && f.existsSync(), orElse: () => null);
  if (file == null) {
    throw StateError('no $_fromRepository beside package:labwright_rsrc or above the working directory');
  }
  return LwDescriptionModel.parse(file.readAsStringSync());
}();

/// The description of [table].
LwTableInfo lwDescribeTable(LwTable table) => lwDescription.tables[table.index];

/// [value] as the enumeration or set of flags whose C name is [enumeration] names it, or null.
String? lwValueText(String enumeration, int value) => lwDescription.byCName[enumeration]?.text(value);

/// The tables a field or case refers to, as [LwTable] values.
extension LwFieldTables on LwFieldInfo {
  /// The table the field refers to, or null.
  LwTable? get refers => refersId == null ? null : LwTable.values[refersId!];
}

/// The table a case refers to, as an [LwTable] value.
extension LwCaseTables on LwCaseInfo {
  /// The table the case refers to, or null.
  LwTable? get refers => refersId == null ? null : LwTable.values[refersId!];
}

/// The table and layer of a table's description, as values of the binding.
extension LwTableInfoTables on LwTableInfo {
  /// The table.
  LwTable get table => LwTable.values[id];

  /// Where its rows come from.
  LwLayer get layer => LwLayer.values.byName(layerName);
}
