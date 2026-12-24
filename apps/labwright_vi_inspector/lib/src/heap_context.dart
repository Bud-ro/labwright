import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'byte_map.dart';
import 'row_values.dart';
import 'rsrc_facts.dart';

final LwFieldInfo _recordId = fieldNamed(
  lwDescribeTable(LwTable.records),
  'id',
)!;

Map<String, Object?>? recordCatalogRow(LwDocument doc, int record) {
  final key = catalogKey(doc.records, record, _recordId);
  return key == null ? null : LwCatalog.find(key.list, key.key, key.next);
}

String objectName(LwDocument doc, int object) {
  final label = doc.objects.label(object);
  final text = label.isEmpty ? '' : ' "${doc.text(label)}"';
  return '${doc.className(object)}$text · oid ${doc.objects.oid(object)}';
}

String recordName(LwDocument doc, int record) {
  final records = doc.records;
  final shape = records.shape(record);
  final id = '0x${records.id(record).toRadixString(16)}';
  if (shape == LwRecordShape.object) {
    final o = DocumentMap.of(doc).objectOfRecord[record];
    return o == null ? 'object $id' : 'object ${doc.className(o)}';
  }
  final row = recordCatalogRow(doc, record);
  final name = row == null ? 'not in catalog' : '${row['name']}';
  return '${shape.name} $id $name';
}

String titleOf(LwDocument doc, LwTable table, int row) => switch (table) {
  LwTable.records => 'record #$row · ${recordName(doc, row)}',
  LwTable.objects => 'object #$row · ${objectName(doc, row)}',
  LwTable.sections =>
    'section #$row · ${DocumentMap.of(doc).sectionLabel(row)}',
  _ => rowTitle(doc, table, row),
};
