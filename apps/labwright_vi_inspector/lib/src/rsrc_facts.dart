import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

String? tagDoc(int tag) => switch (LwTag.of(tag)) {
  final t? => LwCatalogue.tags.doc(t.row),
  null => null,
};

String typeCodeName(int code) => switch (LwTypeCode.of(code)) {
  final t? => LwCatalogue.typeCodes.name(t.row),
  null => '0x${code.toRadixString(16)}',
};

String? classNameOf(int? row) =>
    row == null ? null : LwCatalogue.classes.name(row);

extension RsrcFacts on RsrcDocument {
  String fileKind() => fourccText(files.kind(0));

  String fileCreator() => fourccText(files.creator(0));

  String sectionTag(int section) => fourccText(sections.tag(section));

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
    if (table == LwTable.files) return open(section).extents.len(0);
    final extent = extentOf(table, sections.body(section));
    return extent == lwNone ? 0 : extents.len(extent);
  }

  bool rendersWatermark() {
    final watermark = LwSaveStatus.evaluation | LwSaveStatus.student;
    for (var r = 0; r < saveRecords.length; r++) {
      if (saveRecords.statusFlags(r).has(watermark)) return true;
    }
    return false;
  }

  Uint8List inflatedImage() => _inflated[this] ??= emit(inflated: true);

  Uint8List sectionBody(int section) {
    final table = sections.bodyTable(section);
    if (table == LwTable.files) return open(section).inflatedImage();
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

  int poolOf(int type) => typeViews.pool(type);

  int typeAtIndex(int type, int index) {
    final pool = poolOf(type);
    if (pool == lwNone || index >= typePools.typesCount(pool)) return lwNone;
    return typePools.typesFirst(pool) + index;
  }

  String typeLabel(int type) =>
      types.hasLabel(type) ? text(types.label(type)) : '';

  List<String> typeTexts(int type) => [
    for (
      var t = types.textsFirst(type);
      t < types.textsFirst(type) + types.textsCount(type);
      t++
    )
      text(this.texts.text(t)),
  ];

  List<int> typeWords(int type) => [
    for (
      var w = types.wordsFirst(type);
      w < types.wordsFirst(type) + types.wordsCount(type);
      w++
    )
      words.value(w),
  ];

  String typeName(int type) {
    if (type == lwNone || type >= types.length) return '?';
    final shape = types.shape(type);
    final label = typeLabel(type);
    switch (shape) {
      case LwTypeShape.array:
        final element = typeAtIndex(type, types.a(type));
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

  List<String> linkName(int link) => [
    for (
      var t = linkNames.textsFirst(link);
      t < linkNames.textsFirst(link) + linkNames.textsCount(link);
      t++
    )
      text(this.texts.text(t)),
  ];
}

final Expando<Map<int, int>> _extentIndexes = Expando();
final Expando<Uint8List> _inflated = Expando();

const int _tableShift = 32;

int _extentKey(int table, int row) => table << _tableShift | row;

Map<int, int> _extentIndex(RsrcDocument doc) => _extentIndexes[doc] ??= () {
  final extents = doc.extents;
  return <int, int>{
    for (var e = extents.length - 1; e >= 0; e--)
      if (extents.fieldIndex(e) == lwNoField)
        if (extents.table(e) case final table?)
          _extentKey(table.index, extents.row(e)): e,
  };
}();

String? _nonEmpty(RsrcDocument doc, LwSpan span) =>
    span.isEmpty ? null : doc.text(span);

String? fileNameOf(RsrcDocument doc) =>
    doc.summaries.length == 0 ? null : _nonEmpty(doc, doc.summaries.name(0));

String? windowTitleOf(RsrcDocument doc) =>
    doc.summaries.length == 0 ? null : _nonEmpty(doc, doc.summaries.title(0));

List<String> owningLibrariesOf(RsrcDocument doc) {
  if (doc.summaries.length == 0) return const [];
  final first = doc.summaries.librariesFirst(0);
  return [
    for (var t = first; t < first + doc.summaries.librariesCount(0); t++)
      doc.text(doc.derivedTexts.text(t)),
  ];
}

List<int> mainHeapObjects(RsrcDocument doc, LwHeapKind kind) {
  if (doc.summaries.length == 0) return const [];
  final root = kind == LwHeapKind.panel
      ? doc.summaries.panel(0)
      : doc.summaries.diagram(0);
  if (root == lwNone) return const [];
  return [for (var o = root; o < doc.objects.end(root); o++) o];
}

(List<int>, Set<int>) panelDrawRows(RsrcDocument doc, List<int> heap) {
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

String? savingVersionOf(RsrcDocument doc) {
  if (doc.summaries.length == 0 || doc.summaries.version(0) == lwNone)
    return null;
  final v = lwVersionNumbers(doc.versions.version(doc.summaries.version(0)));
  return versionText(v.major, v.minor, v.patch);
}

const int _textPreview = 48;
const int _hexRadix = 16;
const int _spanLenAt = 4;

String fieldValueText(
  RsrcDocument doc,
  LwRows rows,
  int row,
  LwFieldInfo field,
) {
  final data = ByteData.sublistView(rows.rowBytes);
  final at = row * rows.tableId.rowSize + field.offset;
  int word(int k) => data.getUint32(at + k, Endian.host);
  switch (field.type) {
    case LwFieldType.text:
      final text = doc.text(LwSpan.of(word(0), word(_spanLenAt)));
      return '"${text.length > _textPreview ? '${text.substring(0, _textPreview)}…' : text}"';
    case LwFieldType.span || LwFieldType.undecoded || LwFieldType.classed:
      final len = word(_spanLenAt);
      return len == 0 ? '(none)' : '$len B';
    case LwFieldType.fourcc:
      return fourccText(word(0));
    case LwFieldType.row:
      final value = word(0);
      return value == lwNone
          ? 'none'
          : '${field.refers?.name ?? 'row'} #$value';
    case LwFieldType.rows:
      final count = word(_spanLenAt);
      return count == 0
          ? '(none)'
          : '${field.refers?.name ?? 'rows'} #${word(0)} +$count';
    case LwFieldType.bool:
      return '${data.getUint8(at) != 0}';
    case LwFieldType.f32:
      return '${data.getFloat32(at, Endian.host)}';
    case LwFieldType.f64:
      return '${data.getFloat64(at, Endian.host)}';
    case LwFieldType.i16 || LwFieldType.i32 || LwFieldType.i64:
      return _numberText(switch (field.size) {
        2 => data.getInt16(at, Endian.host),
        4 => data.getInt32(at, Endian.host),
        _ => data.getInt64(at, Endian.host),
      });
    case LwFieldType.u8 ||
        LwFieldType.u16 ||
        LwFieldType.u32 ||
        LwFieldType.u64 ||
        LwFieldType.table ||
        LwFieldType.tableId ||
        LwFieldType.code:
      return _numberText(switch (field.size) {
        1 => data.getUint8(at),
        2 => data.getUint16(at, Endian.host),
        4 => word(0),
        _ => data.getUint64(at, Endian.host),
      });
  }
}

String _numberText(int value) => value > _hexRadix
    ? '$value (0x${value.toRadixString(_hexRadix)})'
    : '$value';

extension HeapFacts on RsrcDocument {
  int? _classRow(int object) => LwCatalogue.classes.find(
    code: objects.classCode(object),
    heap: objects.heap(object),
  );

  String className(int object) =>
      classNameOf(_classRow(object)) ??
      'class 0x${objects.classCode(object).toRadixString(_hexRadix)}';

  LwStanding classStanding(int object) => switch (_classRow(object)) {
    final k? => LwCatalogue.classes.standing(k),
    null => LwStanding.unnamed,
  };
}
