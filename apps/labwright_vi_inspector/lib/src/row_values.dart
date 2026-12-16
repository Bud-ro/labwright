import 'dart:typed_data';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

enum Grade {
  decoded('decoded'),
  classed('classed'),
  undecoded('undecoded'),
  roleUnknown('role not known'),
  notObserved('not observed'),
  notInCatalog('not in catalog');

  const Grade(this.label);
  final String label;
}

final class FieldView {
  const FieldView({
    required this.index,
    required this.field,
    required this.text,
    this.note,
    this.grade = Grade.decoded,
    this.table,
    this.first = lwNone,
    this.count = 0,
    this.span,
    this.chosen,
    this.selectorValue,
    this.raw = 0,
  });
  final int index;
  final LwFieldInfo field;
  final String text;
  final String? note;
  final Grade grade;
  final LwTable? table;
  final int first;
  final int count;
  final LwSpan? span;
  final LwCaseInfo? chosen;
  final int? selectorValue;
  final int raw;

  bool get links => table != null && count > 0;
}

const int _textPreview = 48;
const int _bytesPreview = 12;
const int _hexRadix = 16;
const int _spanLenAt = 4;
const int _byteBits = 8;
const String _versionLayout = 'lw_version.version';

String tableName(LwTable table) => lwDescribeTable(table).tableName;

int rawField(Uint8List rowBytes, int rowSize, int row, LwFieldInfo field) {
  final data = ByteData.sublistView(rowBytes);
  final at = row * rowSize + field.offset;
  return switch (field.size) {
    1 => data.getUint8(at),
    2 => data.getUint16(at, Endian.host),
    4 => data.getUint32(at, Endian.host),
    _ => data.getUint64(at, Endian.host),
  };
}

LwFieldInfo? fieldNamed(LwTableInfo info, String? name) =>
    name == null ? null : info.fields.where((f) => f.name == name).firstOrNull;

({LwCaseInfo? chosen, int? value}) caseOf(
  LwRows rows,
  int row,
  LwFieldInfo field,
) {
  final by = fieldNamed(lwDescribeTable(rows.tableId), field.selector);
  if (by == null) return (chosen: null, value: null);
  final value = rawField(rows.rowBytes, rows.tableId.rowSize, row, by);
  for (final c in field.cases) {
    if (value & c.mask == c.value) return (chosen: c, value: value);
  }
  return (chosen: null, value: value);
}

String numberText(int value) => value > _hexRadix
    ? '$value (0x${value.toRadixString(_hexRadix)})'
    : '$value';

String hexPreview(Uint8List bytes) {
  final shown = bytes.length > _bytesPreview
      ? bytes.sublist(0, _bytesPreview)
      : bytes;
  final hex = shown
      .map((b) => b.toRadixString(_hexRadix).padLeft(2, '0'))
      .join(' ');
  return bytes.length > _bytesPreview ? '$hex …' : hex;
}

String byteCount(int n) => n == 1 ? '1 byte' : '$n bytes';

String _quoted(String text) =>
    '"${text.length > _textPreview ? '${text.substring(0, _textPreview)}…' : text}"';

String catalogNote(LwTable table, Map<String, dynamic> row) {
  final keys = {for (final k in lwDescribeTable(table).keyPacking) k.field};
  return [
    for (final MapEntry(:key, :value) in row.entries)
      if (!keys.contains(key) &&
          key != 'name' &&
          key != 'reserved' &&
          '$value'.isNotEmpty)
        '$key: $value',
  ].join(' · ');
}

FieldView fieldView(LwDocument doc, LwRows rows, int row, int index) {
  final info = lwDescribeTable(rows.tableId);
  final field = info.fields[index];
  final view = _view(doc, rows, row, index, field, info);
  if (field.flags.has(LwFieldFlags.roleUnknown) &&
      view.grade == Grade.decoded) {
    return FieldView(
      index: index,
      field: field,
      text: view.text,
      note: view.note,
      grade: Grade.roleUnknown,
      table: view.table,
      first: view.first,
      count: view.count,
      span: view.span,
      chosen: view.chosen,
      selectorValue: view.selectorValue,
      raw: view.raw,
    );
  }
  return view;
}

List<FieldView> rowView(LwDocument doc, LwTable table, int row) {
  final rows = doc.rowsOf(table);
  return [
    for (var i = 0; i < lwDescribeTable(table).fields.length; i++)
      fieldView(doc, rows, row, i),
  ];
}

FieldView _view(
  LwDocument doc,
  LwRows rows,
  int row,
  int index,
  LwFieldInfo field,
  LwTableInfo info,
) {
  final data = ByteData.sublistView(rows.rowBytes);
  final at = row * rows.tableId.rowSize + field.offset;
  int word(int k) => data.getUint32(at + k, Endian.host);
  final raw = rawField(rows.rowBytes, rows.tableId.rowSize, row, field);
  final (:chosen, value: selectorValue) = field.selector == null
      ? (chosen: null, value: null)
      : caseOf(rows, row, field);
  final type = chosen?.type ?? field.type;
  final refers = chosen == null ? field.refers : chosen.refers;
  FieldView make(
    String text, {
    String? note,
    Grade grade = Grade.decoded,
    LwTable? table,
    int first = lwNone,
    int count = 0,
    LwSpan? span,
  }) => FieldView(
    index: index,
    field: field,
    text: text,
    note: note,
    grade: grade,
    table: table,
    first: first,
    count: count,
    span: span,
    chosen: chosen,
    selectorValue: selectorValue,
    raw: raw,
  );
  if (field.selector != null &&
      chosen == null &&
      field.otherwise == 'nothing') {
    return make(
      'nothing',
      note:
          'no case holds for ${field.selector} = ${numberText(selectorValue ?? 0)}',
    );
  }
  switch (type) {
    case LwFieldType.text:
      final span = LwSpan.of(word(0), word(_spanLenAt));
      if (span.isEmpty) return make('(empty)');
      final text = doc.text(span);
      return make('${_quoted(text)} · ${byteCount(span.len)}', span: span);
    case LwFieldType.span || LwFieldType.undecoded || LwFieldType.classed:
      final span = LwSpan.of(word(0), word(_spanLenAt));
      final grade = switch (type) {
        LwFieldType.undecoded => Grade.undecoded,
        LwFieldType.classed => Grade.classed,
        _ => Grade.decoded,
      };
      if (span.isEmpty) return make('(none)');
      return make(
        '${byteCount(span.len)}: ${hexPreview(doc.bytes(span))}',
        grade: grade,
        span: span,
      );
    case LwFieldType.fourcc:
      final text =
          '\'${lwFourccText(raw)}\' (0x${raw.toRadixString(_hexRadix).padLeft(8, '0')})';
      if (refers != null && lwDescribeTable(refers).layerName == 'catalog') {
        return _catalog(make, text, refers, raw);
      }
      return make(text);
    case LwFieldType.row:
      if (raw == lwNone) return make('none');
      final table =
          refers ??
          (field.otherwise == 'selected_table_row' &&
                  selectorValue != null &&
                  selectorValue < LwTable.values.length
              ? LwTable.values[selectorValue]
              : null);
      if (table == null) return make('row $raw');
      if (field.otherwise == 'selected_table_row' &&
          table == LwTable.file &&
          chosen != null) {
        return make(
          '$raw',
          note: 'its place among the sections that hold a file',
        );
      }
      return make(
        '${tableName(table)} #$raw',
        table: table,
        first: raw,
        count: 1,
      );
    case LwFieldType.rows:
      final first = word(0), count = word(_spanLenAt);
      if (count == 0 || refers == null) return make('(none)');
      return make(
        count == 1
            ? '${tableName(refers)} #$first · 1 row'
            : '${tableName(refers)} #$first … #${first + count - 1} · $count rows',
        table: refers,
        first: first,
        count: count,
      );
    case LwFieldType.code:
      if (refers == null) return make(numberText(raw));
      var key = raw;
      if (field.otherwise == 'next_key_part' && selectorValue != null) {
        final packing = lwDescribeTable(refers).keyPacking;
        if (packing.length > 1) key |= selectorValue << packing[1].shift;
      }
      return _catalog(make, numberText(raw), refers, key);
    case LwFieldType.bool:
      return make(raw != 0 ? 'true' : 'false');
    case LwFieldType.f32:
      return make('${data.getFloat32(at, Endian.host)}');
    case LwFieldType.f64:
      return make('${data.getFloat64(at, Endian.host)}');
    case LwFieldType.table || LwFieldType.tableId:
      if (raw == (1 << (_byteBits * field.size)) - 1) return make('none');
      return make(
        raw < LwTable.values.length
            ? tableName(LwTable.values[raw])
            : numberText(raw),
      );
    case LwFieldType.i16 || LwFieldType.i32 || LwFieldType.i64:
      final value = switch (field.size) {
        2 => data.getInt16(at, Endian.host),
        4 => data.getInt32(at, Endian.host),
        _ => data.getInt64(at, Endian.host),
      };
      return _named(make, field, value);
    case LwFieldType.u8 ||
        LwFieldType.u16 ||
        LwFieldType.u32 ||
        LwFieldType.u64:
      if (field.flags.has(LwFieldFlags.nullable) &&
          raw == (1 << (_byteBits * field.size)) - 1) {
        return make('none');
      }
      if (field.values == null && field.doc.contains(_versionLayout) ||
          info.table == LwTable.versions && field.name == 'version') {
        final v = lwVersionNumbers(raw);
        return make(
          '${v.major}.${v.minor}${v.patch == 0 ? '' : '.${v.patch}'}',
          note:
              'version word 0x${raw.toRadixString(_hexRadix).padLeft(8, '0')}',
        );
      }
      return _named(make, field, raw);
  }
}

FieldView _catalog(
  FieldView Function(String, {String? note, Grade grade}) make,
  String number,
  LwTable table,
  int key,
) {
  final row = lwCatalogRow(table, key);
  if (row == null) {
    return make(
      number,
      note: 'no row of ${tableName(table)} has this key',
      grade: Grade.notInCatalog,
    );
  }
  final name = '${row['name'] ?? ''}';
  return make(
    name.isEmpty ? number : '$name · $number',
    note: '${tableName(table)}: ${catalogNote(table, row)}',
  );
}

FieldView _named(
  FieldView Function(String, {String? note, Grade grade}) make,
  LwFieldInfo field,
  int value,
) {
  final enumeration = field.values == null
      ? null
      : lwDescription.byCName[field.values];
  if (enumeration == null) return make(numberText(value));
  final name = enumeration.text(value);
  if (name == null)
    return make(
      '${numberText(value)} (unnamed)',
      note: 'no value of ${enumeration.name} is $value',
    );
  if (!enumeration.isFlag) {
    final v = enumeration.values.firstWhere((v) => v.value == value);
    return make(
      name,
      note: v.doc.isEmpty ? null : v.doc,
      grade: v.observed ? Grade.decoded : Grade.notObserved,
    );
  }
  final unobserved = [
    for (final v in enumeration.values)
      if (!v.observed && value & v.value == v.value && v.value != 0) v.name,
  ];
  return make(
    value == 0 ? 'none' : '$name (0x${value.toRadixString(_hexRadix)})',
    grade: unobserved.isEmpty ? Grade.decoded : Grade.notObserved,
  );
}

String rowTitle(LwDocument doc, LwTable table, int row) {
  final head = '${tableName(table)} #$row';
  final hint = rowHint(doc, table, row);
  return hint == null ? head : '$head · $hint';
}

String? rowHint(LwDocument doc, LwTable table, int row) {
  final rows = doc.rowsOf(table);
  if (row >= rows.length) return null;
  final fields = lwDescribeTable(table).fields;
  String? enumHint;
  for (var i = 0; i < fields.length; i++) {
    final f = fields[i];
    if (f.flags.has(LwFieldFlags.roleUnknown)) continue;
    switch (f.type) {
      case LwFieldType.text:
        final v = fieldView(doc, rows, row, i);
        if (v.span != null) return v.text.split(' · ').first;
      case LwFieldType.code || LwFieldType.fourcc
          when f.refers != null || f.type == LwFieldType.fourcc:
        final v = fieldView(doc, rows, row, i);
        if (v.grade != Grade.notInCatalog) return v.text.split(' · ').first;
      case _ when f.values != null && enumHint == null && !f.isKey:
        final v = fieldView(doc, rows, row, i);
        enumHint = '${f.name} ${v.text}';
      case _:
    }
  }
  return enumHint;
}
