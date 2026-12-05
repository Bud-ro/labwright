import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

final Map<int, String> _tagNames = {
  for (var i = 0; i < LwCatalogue.tags.length; i++)
    LwCatalogue.tags.tag(i): LwCatalogue.tags.name(i),
};

final Map<int, String> _tagDocs = {
  for (var i = 0; i < LwCatalogue.tags.length; i++)
    LwCatalogue.tags.tag(i): LwCatalogue.tags.doc(i),
};

final Map<int, String> _typeCodeNames = {
  for (var i = 0; i < LwCatalogue.typeCodes.length; i++)
    LwCatalogue.typeCodes.code(i): LwCatalogue.typeCodes.name(i),
};

String? tagName(int tag) => _tagNames[tag];

String? tagDoc(int tag) => _tagDocs[tag];

String typeCodeName(int code) =>
    _typeCodeNames[code] ?? '0x${code.toRadixString(16)}';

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

  int sectionExtent(int section) => extentOf(LwTable.sections, section);

  bool rendersWatermark() {
    final watermark = LwSaveStatus.evaluation | LwSaveStatus.student;
    for (var r = 0; r < saveRecords.length; r++) {
      if (saveRecords[r].statusFlags.has(watermark)) return true;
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

  int poolOf(int type) {
    for (var p = 0; p < typePools.length; p++) {
      final first = typePools.typesFirst(p);
      if (type >= first &&
          type < first + typePools.typesCount(p) + typePools.nestedCount(p))
        return p;
    }
    return lwNone;
  }

  int typeAtIndex(int type, int index) {
    final pool = poolOf(type);
    if (pool == lwNone || index >= typePools.typesCount(pool)) return lwNone;
    return typePools.typesFirst(pool) + index;
  }

  String typeLabel(int type) =>
      types.hasLabel(type) != 0 ? text(types.label(type)) : '';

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
    final shape = LwTypeShape.of(types.shape(type));
    final label = typeLabel(type);
    switch (shape) {
      case LwTypeShape.typeArray:
        final element = typeAtIndex(type, types.a(type));
        return '${element == lwNone ? '?' : typeName(element)}${'[]' * types.wordsCount(type)}';
      case LwTypeShape.typeCluster ||
              LwTypeShape.typeTypedef ||
              LwTypeShape.typeEnum
          when label.isNotEmpty:
        return label;
      default:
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
    if (LwDrawFlags(draws.flags(d)).has(LwDrawFlags.label)) labels.add(o);
  }
  return (drawn, labels);
}

String versionText(int major, int minor, int patch) =>
    patch == 0 ? '$major.$minor' : '$major.$minor.$patch';

String? savingVersionOf(RsrcDocument doc) =>
    doc.summaries.length == 0 || doc.summaries.version(0) == lwNone
    ? null
    : versionText(
        doc.summaries.major(0),
        doc.summaries.minor(0),
        doc.summaries.patch(0),
      );

const int _textPreview = 48;
const int _hexRadix = 16;

String fieldValueText(
  RsrcDocument doc,
  LwRows rows,
  int row,
  LwFieldInfo field,
  int index,
) {
  final value = rows.field(row, index);
  switch (field.type) {
    case LwFieldType.text:
      final span = LwSpan(value as int);
      final text = doc.text(span);
      return '"${text.length > _textPreview ? '${text.substring(0, _textPreview)}…' : text}"';
    case LwFieldType.span || LwFieldType.undecoded:
      final span = LwSpan(value as int);
      return span.isEmpty ? '(none)' : '${span.len} B';
    case LwFieldType.fourcc:
      return fourccText(value as int);
    case LwFieldType.row:
      return value == lwNone
          ? 'none'
          : '${field.refers?.name ?? 'row'} #$value';
    case LwFieldType.rows:
      final (first, count) = value as (int, int);
      return count == 0
          ? '(none)'
          : '${field.refers?.name ?? 'rows'} #$first +$count';
    default:
      return value is int && value > _hexRadix
          ? '$value (0x${value.toRadixString(_hexRadix)})'
          : '$value';
  }
}

extension HeapFacts on RsrcDocument {
  String className(int object) =>
      _classNames[objects.heap(object) << _classHeapShift |
          objects.classCode(object)] ??
      'class 0x${objects.classCode(object).toRadixString(_hexRadix)}';

  LwStanding classStanding(int object) =>
      _classStandings[objects.heap(object) << _classHeapShift |
          objects.classCode(object)] ??
      LwStanding.unnamed;
}

const int _classHeapShift = 16;

final Map<int, String> _classNames = {
  for (var i = 0; i < LwCatalogue.classes.length; i++)
    LwCatalogue.classes.heap(i) << _classHeapShift |
        LwCatalogue.classes.code(i): LwCatalogue.classes.name(
      i,
    ),
};

final Map<int, LwStanding> _classStandings = {
  for (var i = 0; i < LwCatalogue.classes.length; i++)
    LwCatalogue.classes.heap(i) << _classHeapShift |
        LwCatalogue.classes.code(i): LwStanding.of(
      LwCatalogue.classes.standing(i),
    ),
};
