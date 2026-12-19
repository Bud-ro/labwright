/// The description of the library's tables, from the description file
/// (`native/rsrc/description/labwright_rsrc.json`) that the build tool writes from the declarations, which
/// this library embeds:
/// for programs that show any table's rows field by field, as an inspector does. A program that only
/// reads rows needs `package:labwright_rsrc/labwright_rsrc.dart` alone.
library;

import 'labwright_rsrc.dart';
import 'src/description.g.dart';
import 'src/description_model.dart';

export 'src/description_model.dart'
    show
        LwAlso,
        LwCaseInfo,
        LwEnumInfo,
        LwFieldFlags,
        LwFieldInfo,
        LwFieldMeaning,
        LwFieldType,
        LwTableInfo,
        LwValueInfo,
        LwDescriptionModel,
        LwKeyPart,
        LwCatalogModel;

/// The description of the library this package binds, parsed on first use from the copy of its description
/// file that the package's sources embed.
final LwDescriptionModel lwDescription = LwDescriptionModel.parse(lwDescriptionText);

/// The rows of the catalog tables, parsed on first use from the copy of the catalog file that the package's
/// sources embed.
final LwCatalogModel lwCatalogDescription = LwCatalogModel.parse(lwCatalogText, lwDescription);

/// The row of catalog table [table] whose key is [key], each field by name, or null.
Map<String, dynamic>? lwCatalogRow(LwTable table, int key) => lwCatalogDescription.find(table.index, key);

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
