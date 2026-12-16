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
const int _wordBytes = 4;
const int _byteMask = 0xff;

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
  final info = lwDescribeTable(rows.tableId);
  final by = fieldNamed(info, field.selector);
  if (by == null) return (chosen: null, value: null);
  int read(LwFieldInfo f) =>
      rawField(rows.rowBytes, rows.tableId.rowSize, row, f);
  final value = read(by);
  for (final c in field.cases) {
    if (value & c.mask != c.value) continue;
    final also = c.also;
    if (also != null) {
      final second = fieldNamed(info, also.field);
      if (second == null || read(second) & also.mask != also.value) continue;
    }
    return (chosen: c, value: value);
  }
  return (chosen: null, value: value);
}

({LwTable table, int key})? catalogKey(
  LwRows rows,
  int row,
  LwFieldInfo field,
) {
  final (:chosen, value: selectorValue) = field.selector == null
      ? (chosen: null, value: null)
      : caseOf(rows, row, field);
  final refers = chosen == null ? field.refers : chosen.refers;
  final type = chosen?.type ?? field.type;
  if (refers == null || type != LwFieldType.code) return null;
  var key = rawField(rows.rowBytes, rows.tableId.rowSize, row, field);
  final packing = lwDescribeTable(refers).keyPacking;
  final next =
      chosen?.nextPart ??
      (field.otherwise == 'next_key_part' ? selectorValue : null);
  if (next != null && packing.length > 1) key |= next << packing[1].shift;
  return (table: refers, key: key);
}

int typePoolOf(LwDocument doc, LwTable table, int row) {
  final pools = doc.typePools;
  switch (lwDescribeTable(table).typesIn) {
    case 'owner':
      for (var p = 0; p < pools.length; p++) {
        final first = pools.typesFirst(p);
        if (row >= first &&
            row < first + pools.typesCount(p) + pools.nestedCount(p)) {
          return p;
        }
      }
    case 'pool_field':
      final rows = doc.rowsOf(table);
      final f = fieldNamed(lwDescribeTable(table), 'pool');
      if (f != null) return rawField(rows.rowBytes, table.rowSize, row, f);
    case 'document':
      for (var p = 0; p < pools.length; p++) {
        if (pools.grammar(p) == LwTypeGrammar.pool) return p;
      }
  }
  return lwNone;
}

int typeRowOf(LwDocument doc, int pool, LwFieldMeaning meaning, int value) {
  final pools = doc.typePools;
  if (pool == lwNone || pool >= pools.length) return lwNone;
  var index = value;
  if (meaning == LwFieldMeaning.topPosition) {
    if (value < 1 || value > pools.topTypesCount(pool)) return lwNone;
    index = doc.words.value(pools.topTypesFirst(pool) + value - 1);
  }
  if (index >= pools.typesCount(pool)) return lwNone;
  return pools.typesFirst(pool) + index;
}

String versionText(int word) {
  final v = lwVersionNumbers(word);
  final stageByte = word >> _byteBits & _byteMask;
  final stage =
      LwVersionStage.of(stageByte)?.name ??
      'stage 0x${stageByte.toRadixString(_hexRadix)}';
  return '${v.major}.${v.minor}${v.patch == 0 ? '' : '.${v.patch}'}'
      ' $stage build ${word & _byteMask}';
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
      final key = catalogKey(rows, row, field);
      if (key == null) return make(numberText(raw));
      return _catalog(make, numberText(raw), key.table, key.key);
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
      switch (chosen?.meaning ?? field.meaning) {
        case LwFieldMeaning.versionWord:
          return make(
            versionText(raw),
            note:
                'version word 0x${raw.toRadixString(_hexRadix).padLeft(_wordBytes * 2, '0')}',
          );
        case final LwFieldMeaning m:
          final t = typeRowOf(doc, typePoolOf(doc, info.table, row), m, raw);
          final what = m == LwFieldMeaning.typeIndex
              ? 'type index'
              : 'top-level position';
          if (t == lwNone) return make('$what $raw', note: 'names no type');
          return make(
            '$what $raw → ${tableName(LwTable.types)} #$t',
            table: LwTable.types,
            first: t,
            count: 1,
          );
        case null:
          return _named(make, field, raw);
      }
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
      grade: !v.observed
          ? Grade.notObserved
          : v.roleUnknown
          ? Grade.roleUnknown
          : Grade.decoded,
    );
  }
  final set = [
    for (final v in enumeration.values)
      if (value & v.value == v.value && v.value != 0) v,
  ];
  return make(
    value == 0 ? 'none' : '$name (0x${value.toRadixString(_hexRadix)})',
    grade: set.any((v) => !v.observed)
        ? Grade.notObserved
        : set.any((v) => v.roleUnknown)
        ? Grade.roleUnknown
        : Grade.decoded,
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
