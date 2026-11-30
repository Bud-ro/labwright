/// A parsed file as flat tables: [ViDoc.parse] reads the container, inflates the sections and
/// walks the heaps in one call, [ViSection] views one row of the section table, and
/// [ViDoc.emit] writes the file back with edited sections.
library;

import 'dart:typed_data';

import '../container.dart';
import '../generated/doc_tables.dart';
import 'produce_doc.dart';
import 'produce_emit.dart';

/// One section: a view of row [row] of [doc]'s section table.
final class ViSection {
  ViSection._(this.doc, this.row);

  /// A section of its own, outside any file: [bytes] is its payload, inflated from [stored]
  /// when [compressed].
  factory ViSection.loose(
    String tag,
    Uint8List bytes, {
    int index = 0,
    int secRel = 0,
    Uint8List? stored,
    bool compressed = false,
  }) => ViDoc._(
    produceLoose([
      (tag: tag, index: index, secRel: secRel, stored: stored ?? bytes, bytes: bytes, compressed: compressed),
    ], heaps: false),
    heapsWalked: false,
  ).sections.single;

  final ViDoc doc;

  final int row;

  late final String tag = fourCcText(doc.tables.section.tag[row]);

  /// Position among the block's sections.
  int get index => doc.tables.section.index[row];

  SectionSpace get space => SectionSpace.of(doc.tables.section.space[row]);

  /// The offset of the section's length word within the data area.
  int get secRel => doc.tables.section.secRel[row];

  /// The payload as the file stores it.
  Uint8List get stored {
    final at = doc.tables.section.storedAt[row];
    return Uint8List.sublistView(doc.tables.file, at, at + doc.tables.section.storedLen[row]);
  }

  /// Whether the file stores the payload behind the compressed envelope.
  bool get compressed => doc.tables.section.compressed[row] != 0;

  /// The payload, inflated when [compressed].
  Uint8List get bytes {
    final at = doc.tables.section.bodyAt[row];
    return Uint8List.sublistView(compressed ? doc.tables.inflated : doc.tables.file, at, at + length);
  }

  /// The byte length of [bytes].
  int get length => doc.tables.section.bodyLen[row];
}

/// Everything one parse reads out of a file, as the tables of [tables].
final class ViDoc {
  ViDoc._(this.tables, {bool heapsWalked = true}) : _heapsWalked = heapsWalked;

  final bool _heapsWalked;

  /// Parses [bytes]; throws a `ViFormatException` when they do not hold an RSRC header and
  /// block list.
  /// [heaps] false leaves the heap tables empty.
  factory ViDoc.parse(Uint8List bytes, {bool heaps = true}) =>
      ViDoc._(produceDoc(bytes, heaps: heaps), heapsWalked: heaps);

  /// A document whose heap tables no model has taken yet, over [sections]: the one they belong
  /// to or a fresh parse of its file when they are all of its own sections in order, else a
  /// document over copies of them with no container.
  factory ViDoc.ofSections(Iterable<ViSection> sections) {
    final list = sections is List<ViSection> ? sections : sections.toList();
    final doc = list.isEmpty ? null : list.first.doc;
    if (doc != null) {
      final own = doc.sections;
      var same = own.length == list.length;
      for (var i = 0; same && i < own.length; i++) {
        same = identical(own[i], list[i]);
      }
      if (same && doc._heapsWalked && !doc.modelled) return doc;
      if (same && doc.hasContainer) return ViDoc.parse(doc.file);
    }
    return ViDoc._(
      produceLoose([
        for (final section in list)
          (
            tag: section.tag,
            index: section.index,
            secRel: section.secRel,
            stored: section.stored,
            bytes: section.bytes,
            compressed: section.compressed,
          ),
      ]),
    );
  }

  final DocTables tables;

  /// Whether a model's object views read and write the heap tables; a second model over the
  /// same sections takes a document of its own.
  bool modelled = false;

  /// The bytes the document was parsed from.
  Uint8List get file => tables.file;

  /// Whether the document was parsed from a file rather than built over loose sections.
  bool get hasContainer => tables.container.length != 0;

  int get formatVersion => tables.container.formatVersion[0];

  String get fileType => fourCcText(tables.container.fileType[0]);

  String get creator => fourCcText(tables.container.creator[0]);

  /// Start of the info area within the file.
  int get infoOffset => tables.container.infoOffset[0];

  int get infoSize => tables.container.infoSize[0];

  /// Start of the data area within the file.
  int get dataOffset => tables.container.dataOffset[0];

  int get dataSize => tables.container.dataSize[0];

  /// The VI name from the info area; null when it carries none.
  String? get name {
    final at = tables.container.nameAt[0], length = tables.container.nameLen[0];
    return length == 0 ? null : String.fromCharCodes(file, at, at + length);
  }

  /// The tag, stored section count and descriptor offset of every block-list entry present.
  List<({String tag, int sectionCountMinus1, int descRel})> get blocks => [
    for (var row = 0; row < tables.block.length; row++)
      (
        tag: fourCcText(tables.block.tag[row]),
        sectionCountMinus1: tables.block.sectionCountMinus1[row],
        descRel: tables.block.descRel[row],
      ),
  ];

  int get _ownSections => hasContainer ? tables.container.ownSections[0] : tables.section.length;

  /// The file's own sections, in block-list order.
  late final List<ViSection> sections = List.unmodifiable([
    for (var row = 0; row < _ownSections; row++) ViSection._(this, row),
  ]);

  /// The sections of embedded resources (`LIBN`, `VINS`).
  late final List<ViSection> embeddedSections = List.unmodifiable([
    for (var row = _ownSections; row < tables.section.length; row++) ViSection._(this, row),
  ]);

  /// The file with the sections at [payloadBySecRel]'s keys carrying those stored payloads.
  /// With [realign], the gaps between sections are kept until a section changes length and
  /// from there each section is preceded by the zero padding that keeps it four-byte aligned;
  /// without, every gap is kept as it is. Throws a `ViFormatException` when the info area does
  /// not parse or cannot follow a section that moved.
  Uint8List emit({Map<int, Uint8List> payloadBySecRel = const {}, bool realign = true}) =>
      emitDoc(tables, payloadBySecRel, realign: realign);

  /// The data area as the own sections in `secRel` order and the bytes between them.
  late final List<ViDataSegment> dataSegments = List.unmodifiable(dataSegmentsOf(tables));
}
