import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'byte_map.dart';
import 'row_values.dart';
import 'rsrc_facts.dart';

LwIdSpace spaceOf(LwRecordShape shape, LwRecordFlags form) => switch (shape) {
  LwRecordShape.bytes when form.has(LwRecordFlags.opcode) => LwIdSpace.opcode,
  LwRecordShape.number ||
  LwRecordShape.bytes ||
  LwRecordShape.object => LwIdSpace.attribute,
  LwRecordShape.reference => LwIdSpace.reference,
  LwRecordShape.list => LwIdSpace.list,
  LwRecordShape.token => LwIdSpace.token,
};

int attributeRow(LwDocument doc, int record) {
  final shape = doc.records.shape(record);
  if (shape == LwRecordShape.object) return lwNone;
  return LwCatalog.attributes.find(
    id: doc.records.id(record),
    idSpace: spaceOf(shape, doc.records.flags(record)),
  );
}

bool undecodedRecord(DocumentMap map, int record) {
  final doc = map.doc;
  if (doc.records.shape(record) != LwRecordShape.bytes) return false;
  final a = attributeRow(doc, record);
  if (a == lwNone) return true;
  if (a == LwAttribute.defaultData.row) {
    return !map.readDefaults.contains(enclosingObject(map, record));
  }
  final kind = LwCatalog.attributes.valueKind(a);
  return kind == LwValueKind.unknown || kind == LwValueKind.number;
}

int enclosingObject(DocumentMap map, int record) {
  for (var r = map.recordParents[record]; r >= 0; r = map.recordParents[r]) {
    if (map.objectOfRecord[r] case final o?) return o;
  }
  return lwNone;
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
  final a = attributeRow(doc, record);
  final name = a == lwNone ? 'not in catalog' : LwCatalog.attributes.name(a);
  return '${shape.name} $id $name';
}

final class HeapContext {
  const HeapContext(this.records, this.objects);
  final List<int> records;
  final List<int> objects;
  int get object => objects.isEmpty ? lwNone : objects.last;
}

HeapContext heapContext(DocumentMap map, int record) {
  final doc = map.doc;
  final records = <int>[];
  for (var r = record; r >= 0; r = map.recordParents[r]) {
    records.add(r);
  }
  records.setAll(0, records.reversed.toList());
  var object = lwNone;
  for (final r in records.reversed) {
    if (map.objectOfRecord[r] case final o?) {
      object = o;
      break;
    }
  }
  final objects = <int>[];
  for (var o = object; o != lwNone; o = doc.objects.parent(o)) {
    objects.add(o);
  }
  return HeapContext(records, objects.reversed.toList());
}

String titleOf(LwDocument doc, LwTable table, int row) => switch (table) {
  LwTable.records => 'record #$row · ${recordName(doc, row)}',
  LwTable.objects => 'object #$row · ${objectName(doc, row)}',
  LwTable.sections =>
    'section #$row · ${DocumentMap.of(doc).sectionLabel(row)}',
  _ => rowTitle(doc, table, row),
};
