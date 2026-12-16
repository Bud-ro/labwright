import 'dart:typed_data';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

String? tagDoc(int tag) => switch (LwTag.of(tag)) {
  final t? => LwCatalog.tags.doc(t.row),
  null => null,
};

String typeCodeName(int code) => switch (LwTypeCode.of(code)) {
  final t? => LwCatalog.typeCodes.name(t.row),
  null => '0x${code.toRadixString(16)}',
};

String? classNameOf(int row) =>
    row == lwNone ? null : LwCatalog.classes.name(row);

extension RsrcFacts on LwDocument {
  String fileKind() => lwFourccText(file.kind(0));

  String fileCreator() => lwFourccText(file.creator(0));

  String sectionTag(int section) => lwFourccText(sections.tag(section));

  List<String> tagsInOrder() {
    final seen = <String>{};
    return [
      for (var s = 0; s < sections.length; s++)
        if (seen.add(sectionTag(s))) sectionTag(s),
    ];
  }

  int extentOf(LwTable? table, int row) => table == null
      ? lwNone
      : _extentIndex(this)[_extentKey(table.index, row)] ?? lwNone;

  int bodyLength(int section) {
    final table = sections.bodyTable(section);
    if (table == LwTable.file) return open(section).extents.len(0);
    final extent = extentOf(table, sections.body(section));
    return extent == lwNone ? 0 : extents.len(extent);
  }

  bool rendersWatermark() {
    final watermark = LwViStatusFlags.evaluation | LwViStatusFlags.student;
    for (var r = 0; r < saveRecords.length; r++) {
      if (saveRecords.statusFlags(r).has(watermark)) return true;
    }
    return false;
  }

  Uint8List inflatedImage() => _inflated[this] ??= emit(LwEmitForm.inflated);

  Uint8List sectionBody(int section) {
    final table = sections.bodyTable(section);
    if (table == LwTable.file) return open(section).inflatedImage();
    final extent = extentOf(table, sections.body(section));
    if (extent == lwNone) return Uint8List(0);
    final at = extents.at(extent);
    return Uint8List.sublistView(inflatedImage(), at, at + extents.len(extent));
  }

  int bodyStart(int section) {
    final extent = extentOf(
      sections.bodyTable(section),
      sections.body(section),
    );
    return extent == lwNone ? 0 : extents.at(extent);
  }

  String typeLabel(int type) =>
      types.hasLabel(type) ? text(types.label(type)) : '';

  List<String> typeTexts(int type) => types.texts(type);

  String typeName(int type) {
    if (type == lwNone || type >= types.length) return '?';
    final shape = types.shape(type);
    final label = typeLabel(type);
    switch (shape) {
      case LwTypeShape.array:
        final element = typeViews.element(type);
        return '${element == lwNone ? '?' : typeName(element)}${'[]' * types.wordsCount(type)}';
      case LwTypeShape.cluster || LwTypeShape.typedef || LwTypeShape.enum$
          when label.isNotEmpty:
        return label;
      case LwTypeShape.empty ||
          LwTypeShape.numeric ||
          LwTypeShape.enum$ ||
          LwTypeShape.string ||
          LwTypeShape.cluster ||
          LwTypeShape.function ||
          LwTypeShape.measure ||
          LwTypeShape.refnum ||
          LwTypeShape.pointer ||
          LwTypeShape.typedef ||
          LwTypeShape.poly ||
          LwTypeShape.tag ||
          LwTypeShape.other ||
          LwTypeShape.block ||
          LwTypeShape.blockOf ||
          LwTypeShape.holder ||
          LwTypeShape.map ||
          LwTypeShape.unit:
        return typeCodeName(types.code(type));
    }
  }

  List<String> linkName(int link) => linkNames.texts(link);
}

final Expando<Map<int, int>> _extentIndexes = Expando();
final Expando<Uint8List> _inflated = Expando();

const int _tableShift = 32;

int _extentKey(int table, int row) => table << _tableShift | row;

Map<int, int> _extentIndex(LwDocument doc) => _extentIndexes[doc] ??= () {
  final extents = doc.extents;
  return <int, int>{
    for (var e = extents.length - 1; e >= 0; e--)
      if (extents.fieldIndex(e) == lwNoField)
        if (extents.table(e) case final table?)
          _extentKey(table.index, extents.row(e)): e,
  };
}();

String? _nonEmpty(LwDocument doc, LwSpan span) =>
    span.isEmpty ? null : doc.text(span);

String? fileNameOf(LwDocument doc) =>
    doc.summary.length == 0 ? null : _nonEmpty(doc, doc.summary.name(0));

String? windowTitleOf(LwDocument doc) =>
    doc.summary.length == 0 ? null : _nonEmpty(doc, doc.summary.title(0));

List<String> owningLibrariesOf(LwDocument doc) {
  if (doc.summary.length == 0) return const [];
  return doc.summary.libraries(0);
}

List<int> mainHeapObjects(LwDocument doc, LwHeapKind kind) {
  if (doc.summary.length == 0) return const [];
  final root = kind == LwHeapKind.panel
      ? doc.summary.panel(0)
      : doc.summary.diagram(0);
  if (root == lwNone) return const [];
  return [for (var o = root; o < doc.objects.end(root); o++) o];
}

(List<int>, Set<int>) panelDrawRows(LwDocument doc, List<int> heap) {
  if (heap.isEmpty) return (const [], const {});
  final first = heap.first, end = heap.last + 1;
  final draws = doc.draws;
  final drawn = <int>[];
  final labels = <int>{};
  for (var d = 0; d < draws.length; d++) {
    final o = draws.object(d);
    if (o < first || o >= end) continue;
    drawn.add(o);
    if (draws.flags(d).has(LwDrawFlags.label)) labels.add(o);
  }
  return (drawn, labels);
}

String versionText(int major, int minor, int patch) =>
    patch == 0 ? '$major.$minor' : '$major.$minor.$patch';

String? savingVersionOf(LwDocument doc) {
  if (doc.summary.length == 0 || doc.summary.versionRow(0) == lwNone)
    return null;
  final v = lwVersionNumbers(doc.versions.version(doc.summary.versionRow(0)));
  return versionText(v.major, v.minor, v.patch);
}

const int _textPreview = 48;
const int _hexRadix = 16;
const int _spanLenAt = 4;

/// The first sentence of a field's or table's documentation, which stands alone.
String docSummary(String doc) {
  final paragraph = doc.indexOf('\n\n');
  return paragraph < 0 ? doc : doc.substring(0, paragraph);
}

/// The value of [field] in [row] of [rows], read as the description says: an enumeration by
/// the names of its value or bits, a row or run by its table, a key by its catalog, a field whose
/// meaning another field selects by the case that holds, and what is not understood marked so.
String fieldValueText(LwDocument doc, LwRows rows, int row, LwFieldInfo field) {
  final text = _valueText(doc, rows, row, field);
  return field.flags.has(LwFieldFlags.roleUnknown)
      ? '$text · role not known'
      : text;
}

int _raw(ByteData data, int at, int size) => switch (size) {
  1 => data.getUint8(at),
  2 => data.getUint16(at, Endian.host),
  4 => data.getUint32(at, Endian.host),
  _ => data.getUint64(at, Endian.host),
};

LwCaseInfo? _caseOf(LwDocument doc, LwRows rows, int row, LwFieldInfo field) {
  final selector = field.selector;
  if (selector == null) return null;
  final info = lwDescribeTable(rows.tableId);
  final by = info.fields.where((f) => f.name == selector).firstOrNull;
  if (by == null) return null;
  final data = ByteData.sublistView(rows.rowBytes);
  final value = _raw(data, row * rows.tableId.rowSize + by.offset, by.size);
  for (final c in field.cases) {
    if (value & c.mask == c.value) return c;
  }
  return null;
}

String _valueText(LwDocument doc, LwRows rows, int row, LwFieldInfo field) {
  final data = ByteData.sublistView(rows.rowBytes);
  final at = row * rows.tableId.rowSize + field.offset;
  int word(int k) => data.getUint32(at + k, Endian.host);
  final selected = _caseOf(doc, rows, row, field);
  final type = selected?.type ?? field.type;
  final refers = selected == null ? field.refers : selected.refers;
  if (field.selector != null &&
      selected == null &&
      field.type != LwFieldType.row &&
      field.type != LwFieldType.code) {
    return 'nothing (by ${field.selector}) ${_numberText(_raw(data, at, field.size))}';
  }
  switch (type) {
    case LwFieldType.text:
      final text = doc.text(LwSpan.of(word(0), word(_spanLenAt)));
      return '"${text.length > _textPreview ? '${text.substring(0, _textPreview)}…' : text}"';
    case LwFieldType.span:
      final len = word(_spanLenAt);
      return len == 0 ? '(none)' : '$len B';
    case LwFieldType.undecoded || LwFieldType.classed:
      final len = word(_spanLenAt);
      return len == 0 ? '(none)' : '${type.name} $len B';
    case LwFieldType.fourcc:
      return lwFourccText(word(0));
    case LwFieldType.row:
      final value = word(0);
      if (value == lwNone) return 'none';
      final table = refers ?? _selectedTable(rows, row, field);
      return '${table?.name ?? 'row'} #$value';
    case LwFieldType.rows:
      final count = word(_spanLenAt);
      return count == 0
          ? '(none)'
          : '${refers?.name ?? 'rows'} #${word(0)} +$count';
    case LwFieldType.code:
      final key = _raw(data, at, field.size);
      return '${refers?.name ?? 'key'} ${_numberText(key)}';
    case LwFieldType.bool:
      return '${data.getUint8(at) != 0}';
    case LwFieldType.f32:
      return '${data.getFloat32(at, Endian.host)}';
    case LwFieldType.f64:
      return '${data.getFloat64(at, Endian.host)}';
    case LwFieldType.table || LwFieldType.tableId:
      final t = _raw(data, at, field.size);
      return t < LwTable.values.length
          ? LwTable.values[t].name
          : _numberText(t);
    case LwFieldType.i16 || LwFieldType.i32 || LwFieldType.i64:
      final value = switch (field.size) {
        2 => data.getInt16(at, Endian.host),
        4 => data.getInt32(at, Endian.host),
        _ => data.getInt64(at, Endian.host),
      };
      return _named(field, value, _numberText(value));
    case LwFieldType.u8 ||
        LwFieldType.u16 ||
        LwFieldType.u32 ||
        LwFieldType.u64:
      final value = _raw(data, at, field.size);
      if (field.flags.has(LwFieldFlags.nullable) &&
          value == (1 << (8 * field.size)) - 1)
        return 'none';
      return _named(field, value, _numberText(value));
  }
}

String _named(LwFieldInfo field, int value, String number) {
  final enumeration = field.values;
  if (enumeration == null) return number;
  final name = lwValueText(enumeration, value);
  return name == null ? '$number (unnamed)' : '$name ($number)';
}

LwTable? _selectedTable(LwRows rows, int row, LwFieldInfo field) {
  final selector = field.selector;
  if (selector == null) return null;
  final by = lwDescribeTable(
    rows.tableId,
  ).fields.where((f) => f.name == selector).firstOrNull;
  if (by == null) return null;
  final data = ByteData.sublistView(rows.rowBytes);
  final t = _raw(data, row * rows.tableId.rowSize + by.offset, by.size);
  return t < LwTable.values.length ? LwTable.values[t] : null;
}

String _numberText(int value) => value > _hexRadix
    ? '$value (0x${value.toRadixString(_hexRadix)})'
    : '$value';

extension HeapFacts on LwDocument {
  int _classRow(int object) => LwCatalog.classes.find(
    code: objects.classCode(object),
    heap: objects.heap(object),
  );

  String className(int object) =>
      classNameOf(_classRow(object)) ??
      'class 0x${objects.classCode(object).toRadixString(_hexRadix)}';

  LwStanding classStanding(int object) => switch (_classRow(object)) {
    lwNone => LwStanding.unnamed,
    final k => LwCatalog.classes.standing(k),
  };
}
