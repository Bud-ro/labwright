import 'dart:typed_data';

import '../container.dart';
import '../generated/doc_tables.dart';
import 'native_doc.dart';

final class ViSection {
  ViSection._(this.doc, this.row);
  factory ViSection.loose(
    String tag,
    Uint8List bytes, {
    int index = 0,
    int secRel = 0,
    Uint8List? stored,
    bool compressed = false,
    bool spans = false,
  }) => ViDoc._(
    parseLooseNative(
      [
        (
          tag: fourCcWord(tag),
          index: index,
          secRel: secRel,
          stored: stored ?? bytes,
          bytes: bytes,
          compressed: compressed,
        ),
      ],
      heaps: spans,
      spans: spans,
    ),
    heapsWalked: spans,
    spansFramed: spans,
  ).sections.single;
  final ViDoc doc;
  final int row;
  static final Map<int, String> _tagOfWord = {};
  int get tagWord => doc.tables.section.tag[row];
  late final String tag = _tagOfWord[tagWord] ??= fourCcText(tagWord);
  int get index => doc.tables.section.index[row];
  int get sectionId => doc.tables.section.sectionId[row];
  String? get name {
    if (doc.tables.section.nameOffset[row] == RsrcLayout.unnamed) return null;
    final at = doc.tables.section.nameAt[row];
    return String.fromCharCodes(doc.tables.file, at, at + doc.tables.section.nameLen[row]);
  }

  int get word16 => doc.tables.section.word16[row];
  int get secRel => doc.tables.section.secRel[row];
  Uint8List get stored {
    final at = doc.tables.section.storedAt[row];
    return Uint8List.sublistView(doc.tables.file, at, at + doc.tables.section.storedLen[row]);
  }

  int get storedLength => doc.tables.section.storedLen[row];
  bool get compressed => doc.tables.section.compressed[row] != 0;
  Uint8List get bytes {
    final at = doc.tables.section.bodyAt[row];
    return Uint8List.sublistView(compressed ? doc.tables.inflated : doc.tables.file, at, at + length);
  }

  int get length => doc.tables.section.bodyLen[row];
}

final class ViDoc {
  ViDoc._(this._native, {bool heapsWalked = true, bool spansFramed = false})
    : _heapsWalked = heapsWalked,
      _spansFramed = spansFramed;
  final NativeDoc _native;
  final bool _heapsWalked;
  final bool _spansFramed;
  factory ViDoc.parse(Uint8List bytes, {bool heaps = true, bool spans = false, bool types = true}) => ViDoc._(
    parseNative(bytes, heaps: heaps, spans: spans, types: types),
    heapsWalked: heaps,
    spansFramed: heaps && spans,
  );
  factory ViDoc.loose(List<({String tag, Uint8List bytes})> sections) => ViDoc._(
    parseLooseNative([
      for (final section in sections)
        (
          tag: fourCcWord(section.tag),
          index: 0,
          secRel: 0,
          stored: section.bytes,
          bytes: section.bytes,
          compressed: false,
        ),
    ], heaps: false),
    heapsWalked: false,
  );
  factory ViDoc.ofTypes(Uint8List bytes, TypeFrame frame, {int at = 0, int count = 0}) =>
      ViDoc._(parseTypesNative(bytes, frame, at: at, count: count), heapsWalked: false);
  ViDoc framed() {
    if (_spansFramed) return this;
    if (hasContainer) return ViDoc.parse(file, spans: true);
    return ViDoc._(_parseLoose(sections, spans: true), spansFramed: true);
  }

  int? heapOf(ViSection section) {
    final heaps = tables.heap;
    for (var heap = 0; heap < heaps.length; heap++) {
      if (heaps.section[heap] == section.row) return heap;
    }
    return null;
  }

  static NativeDoc _parseLoose(List<ViSection> list, {bool spans = false}) => parseLooseNative(
    [
      for (final section in list)
        (
          tag: section.tagWord,
          index: section.index,
          secRel: section.secRel,
          stored: section.stored,
          bytes: section.bytes,
          compressed: section.compressed,
        ),
    ],
    heaps: true,
    spans: spans,
  );

  static T read<T>(Uint8List bytes, T Function(ViDoc doc) body, {bool heaps = true, bool spans = false}) {
    final doc = ViDoc.parse(bytes, heaps: heaps, spans: spans);
    try {
      return body(doc);
    } finally {
      doc.dispose();
    }
  }

  factory ViDoc.ofSections(Iterable<ViSection> sections) {
    final list = sections is List<ViSection> ? sections : sections.toList();
    final doc = list.isEmpty ? null : list.first.doc;
    if (doc != null) {
      final own = doc.sections;
      var same = own.length == list.length;
      for (var i = 0; same && i < own.length; i++) {
        same = identical(own[i], list[i]);
      }
      if (same && doc._heapsWalked) return doc;
      if (same && doc.hasContainer) return ViDoc.parse(doc.file);
    }
    return ViDoc._(_parseLoose(list));
  }
  DocTables get tables => _native.tables;
  void dispose() => _native.dispose();
  bool get isDisposed => _native.isDisposed;
  Uint8List get file => tables.file;
  bool get hasContainer => tables.container.length != 0;
  int get formatVersion => tables.container.formatVersion[0];
  String get fileType => fourCcText(tables.container.fileType[0]);
  String get creator => fourCcText(tables.container.creator[0]);
  int get infoOffset => tables.container.infoOffset[0];
  int get infoSize => tables.container.infoSize[0];
  int get dataOffset => tables.container.dataOffset[0];
  int get dataSize => tables.container.dataSize[0];
  String? get name {
    if (!hasContainer) return null;
    final at = tables.container.nameAt[0], length = tables.container.nameLen[0];
    return length == 0 ? null : String.fromCharCodes(file, at, at + length);
  }

  List<({String tag, int sectionCountMinus1, int descRel})> get blocks => [
    for (var row = 0; row < tables.block.length; row++)
      (
        tag: fourCcText(tables.block.tag[row]),
        sectionCountMinus1: tables.block.sectionCountMinus1[row],
        descRel: tables.block.descRel[row],
      ),
  ];
  late final List<ViSection> sections = List.unmodifiable([
    for (var row = 0; row < tables.section.length; row++) ViSection._(this, row),
  ]);
  Uint8List emit({
    Map<int, Uint8List> payloadBySecRel = const {},
    Map<int, Uint8List> inflatedBySecRel = const {},
    bool realign = true,
  }) => emitNative(_native, stored: payloadBySecRel, inflated: inflatedBySecRel, realign: realign);
  late final List<ViDataSegment> dataSegments = List.unmodifiable(dataSegmentsOf(tables));
}
