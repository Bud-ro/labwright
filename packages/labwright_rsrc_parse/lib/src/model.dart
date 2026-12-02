import 'dart:io';
import 'dart:typed_data';

import '../labwright_rsrc_parse.dart';
import 'cells/cell_model.dart';
import 'cells/cell_versions.dart';
import 'cells/object_summary.dart' show fromCellSummary;
import 'doc/native_doc.dart' show editTypePoolNative;

/// Everything decoded from one VI that the inspector and transpiler consume: the version and
/// title, per-block component totals, the block diagrams and front panels, the type pool, the
/// sub-VI names, the connector-pane type and the font table; and the sections themselves,
/// which edits change and [serialize] writes back into the file they were loaded from.
class ViModel {
  ViModel({
    required this.version,
    required this.title,
    required this.components,
    this.sections = const <ViSectionBuffer>[],
    this.doc,
    this.blockDiagrams = const <BdDiagram>[],
    this.frontPanels = const <FpPanel>[],
    this.subViNames = const <String>[],
    this.types = const <ViType>[],
    this.connectorPaneType,
    this.paneTerminals = const <FpObject?>[],
    this.fontTable,
    this.onCells = false,
  }) {
    for (final section in sections) {
      section.onEdit = _record;
      if (onCells) section.beforeEdit = _refuseAfterCellEdits;
    }
  }

  /// The version string from `vers`.
  final String? version;

  /// The title from `vers`.
  final String? title;

  final List<BlockComponent> components;

  /// The file's sections, in file order, each holding its inflated payload.
  final List<ViSectionBuffer> sections;

  /// The document the model was built from, whose file [serialize] writes into; null for a
  /// model built without one.
  final ViDoc? doc;

  /// Whether the model was built from the cell document, whose versions its edits then make.
  final bool onCells;

  CellVersions? _versions;
  int? _openGroup;
  final List<ViModel> _reloads = [];

  CellVersions get _cells => _versions ??= _parseCells();

  CellVersions _parseCells() {
    final file = (doc ?? (throw StateError('the model was built without a file to edit'))).file;
    for (final section in sections) {
      if (section.edited) {
        throw StateError(
          'the ${section.tag} section holds a byte edit, which an edit on cells would drop: a model built from '
          'cells takes byte edits of its sections or edits on cells, not both',
        );
      }
    }
    return CellVersions.parse(file);
  }

  void _refuseAfterCellEdits(ViSectionBuffer section) {
    if (_versions == null) return;
    throw StateError(
      'a byte edit of the ${section.tag} section after an edit on cells would be dropped: a model built from '
      'cells takes byte edits of its sections or edits on cells, not both',
    );
  }

  void dispose() {
    doc?.dispose();
    releaseCells(doc);
    _versions?.dispose();
    for (final reload in _reloads) {
      reload.dispose();
    }
  }

  /// The section of [tag] at [index] among the block's sections, or null when the file has
  /// none.
  ViSectionBuffer? section(String tag, [int index = 0]) {
    for (final section in sections) {
      if (section.tag == tag && section.index == index) return section;
    }
    return null;
  }

  /// The save record, `LVSR`, or null when the file has none it can read.
  ViSaveRecord? get saveRecord {
    try {
      return _view(BlockTag.lvsr, ViSaveRecord.new, ViSaveRecord.ofSection);
    } on ViFormatException {
      return null;
    }
  }

  /// A fresh object id for a heap object: one above the highest in use, which `MUID` now
  /// records.
  int allocateUid() {
    if (onCells) return _cells.allocateUid();
    final muid = section(BlockTag.muid.tag)!;
    final uid = ViMaxUid(muid.bytes).maxUid + 1;
    muid.edit((bytes) => ViMaxUid(bytes).maxUid = uid);
    return uid;
  }

  /// The edits made so far, newest last, grouped as [transact] grouped them; an operation
  /// outside a transaction is a group of its own.
  final List<List<ViSectionEdit>> journal = [];

  List<ViSectionEdit>? _open;

  bool _recordsEdits = true;

  /// Runs [body] as one group of edits, which [undo] takes back together.
  T transact<T>(T Function() body) {
    if (onCells) {
      if (_openGroup != null) return body();
      final from = _openGroup = _versions?.position ?? CellVersions.parsed;
      try {
        return body();
      } finally {
        _openGroup = null;
        _versions?.group(from);
      }
    }
    if (_open != null) return body();
    final group = _open = <ViSectionEdit>[];
    try {
      return body();
    } finally {
      _open = null;
      if (group.isNotEmpty) journal.add(group);
    }
  }

  void _record(ViSectionEdit edit) {
    if (!_recordsEdits) return;
    (_open ?? (journal..add([])).last).add(edit);
  }

  /// Takes back the newest group of edits, byte for byte, and rebuilds what those sections
  /// decide: a heap's tree after the heap, the types after `VCTP` or a heap. False when there
  /// is nothing to undo.
  bool undo() {
    if (onCells && _versions != null) {
      if (!_cells.undo()) return false;
      _reloadFromCells();
      return true;
    }
    if (journal.isEmpty) return false;
    final group = journal.removeLast();
    _recordsEdits = false;
    for (final edit in group.reversed) {
      edit.section.splice(edit.start, edit.start + edit.inserted, edit.removed);
    }
    _recordsEdits = true;
    final touched = {for (final edit in group) edit.section};
    for (final heap in heaps) {
      if (touched.contains(sectionOf(heap))) reloadHeap(heap);
    }
    if (touched.any((s) => s.tag == BlockTag.vctp.tag)) reloadTypes();
    return true;
  }

  /// The file with every edited section written back: a section that was stored compressed
  /// is deflated again, the rest are copied as loaded.
  Uint8List serialize() {
    if (onCells && _versions != null) return _cells.serialize();
    final doc = this.doc;
    if (doc == null || !doc.hasContainer) throw StateError('the model was built without a file to write into');
    final edited = [
      for (final section in sections)
        if (section.edited && section.secRel != null) section,
    ];
    if (edited.isEmpty) return doc.emit();
    final stored = {
      for (final segment in doc.dataSegments)
        if (segment is ViSectionData) segment.secRel,
    };
    return doc.emit(
      payloadBySecRel: {
        for (final section in edited)
          if (stored.contains(section.secRel) && !section.compressed) section.secRel!: section.bytes,
      },
      inflatedBySecRel: {
        for (final section in edited)
          if (stored.contains(section.secRel) && section.compressed) section.secRel!: section.bytes,
      },
    );
  }

  /// One diagram per `BDHb` section.
  final List<BdDiagram> blockDiagrams;

  /// One panel per `FPHb` section.
  final List<FpPanel> frontPanels;

  BdDiagram? get primaryBlockDiagram => largestHeap(blockDiagrams);

  /// Sub-VI names recovered from `LIbd`, see [readSubViNames].
  final List<String> subViNames;

  /// The `VCTP` type pool.
  List<ViType> types;

  /// The VI's call signature from `CONP`: one parameter per pane terminal; null without `CONP`.
  ViType? connectorPaneType;

  /// The panel control behind each connector-pane terminal, in pane order; null where the
  /// terminal is unwired or no control answers for it. See [connectorPaneTerminals].
  List<FpObject?> paneTerminals;

  /// Appends [descriptor] to the type pool and returns its index.
  int addType(Uint8List descriptor) {
    final index = types.length;
    _editTypes(TypeEdit.append, descriptor: descriptor);
    return index;
  }

  /// Replaces the descriptor at [index] with [descriptor].
  void replaceType(int index, Uint8List descriptor) =>
      _editTypes(TypeEdit.replace, index: index, descriptor: descriptor);

  /// Makes [indices] the pool's top-level types, in that order.
  void setTopLevelTypes(List<int> indices) => _editTypes(TypeEdit.topLevel, indices: indices);

  void _editTypes(TypeEdit edit, {int index = 0, Uint8List? descriptor, List<int> indices = const []}) {
    if (onCells) {
      throw UnsupportedError(
        'a type pool edit adds or reorders descriptors, which are new structure: set, splice and share take '
        'value and byte cells and subtrees that already exist',
      );
    }
    final vctp = section(BlockTag.vctp.tag)!;
    final edited = editTypePoolNative(vctp.bytes, edit, index: index, descriptor: descriptor, indices: indices);
    transact(() => vctp.replace(edited));
    reloadTypes();
  }

  /// Every heap, block diagrams first.
  List<HeapObjectTree> get heaps => [...blockDiagrams, ...frontPanels];

  /// The heap section [heap] was built from.
  ViSectionBuffer sectionOf(HeapObjectTree heap) =>
      section(heap is BdDiagram ? BlockTag.bdhb.tag : BlockTag.fphb.tag, heap.sectionIndex)!;

  /// Moves [object] by ([dx], [dy]): its bounds record is rewritten in place, and the absolute
  /// bounds of everything inside it follow.
  void moveObject<T extends HeapObject>(HeapObjectTree<T> heap, T object, {required int dx, required int dy}) {
    if (onCells) {
      final bounds = object.bounds;
      if (bounds == null) throw ArgumentError('object ${object.oid} has no bounds record');
      _cells.moveObject(_placeOf(heap, object), dx: dx, dy: dy);
      object.bounds = bounds.shift(dy, dx);
      shiftSubtree(heap, object, dTop: dy, dLeft: dx);
      return;
    }
    final at = object.boundsOffset;
    final bounds = object.bounds;
    if (at == null || bounds == null) throw ArgumentError('object ${object.oid} has no bounds record');
    final moved = bounds.shift(dy, dx);
    transact(() => sectionOf(heap).write(at, moved.toPayload()));
    object.bounds = moved;
    shiftSubtree(heap, object, dTop: dy, dLeft: dx);
  }

  /// Gives [object] the label [text], written as its code units in place of its label record.
  void setLabel<T extends HeapObject>(HeapObjectTree<T> heap, T object, String text) {
    if (onCells) {
      if (!object.hasLabelRecord) throw ArgumentError('object ${object.oid} has no label record');
      _cells.setLabel(_placeOf(heap, object), text);
      final named = heap.parentOf(object);
      if (named != null && !named.hasLabelRecord && named.label == object.label?.trim()) named.label = text.trim();
      object
        ..label = text
        ..labelLength = encodeHeapC4Record(HeapOpcode.caption.byte, text.codeUnits).length;
      return;
    }
    final at = object.labelOffset;
    if (at == null) throw ArgumentError('object ${object.oid} has no label record');
    final record = encodeHeapC4Record(HeapOpcode.caption.byte, text.codeUnits);
    transact(() => sectionOf(heap).splice(at, at + object.labelLength, record));
    final delta = record.length - object.labelLength;
    final named = heap.parentOf(object);
    if (named != null && named.labelOffset == null && named.label == object.label?.trim()) named.label = text.trim();
    object
      ..label = text
      ..labelLength = record.length;
    _shiftHeap(heap, at, delta);
  }

  /// Duplicates [object] with everything inside it right after it, every object in the copy
  /// under a fresh id and the references between them following, widened where a fresh id
  /// needs it. The heap's tree is rebuilt; the result is that tree and the copy.
  ({H heap, T clone}) cloneObject<H extends HeapObjectTree<T>, T extends HeapObject>(H heap, T object) {
    if (onCells) {
      final oid = _cells.cloneObject(_placeOf(heap, object)).object.oid;
      final rebuilt = reloadHeap(heap);
      return (heap: rebuilt, clone: rebuilt.byId[oid]!);
    }
    final section = sectionOf(heap);
    final body = section.bytes;
    final framed = HeapSpans.ofBody(section.tag, body);
    final spans = framed == null
        ? const <HeapSpanInfo>[]
        : [
            for (var index = framed.indexAt(object.offset), end = framed.indexAt(object.end); index < end; index++)
              framed[index],
          ];
    if (spans.isEmpty || spans.last.offset + spans.last.length != object.end) {
      framed?.dispose();
      throw StateError('object ${object.oid} is not framed to its end');
    }
    final ids = <int, int>{};
    final rebuilt = transact(() {
      for (final span in spans) {
        if (span.kind == HeapSpanKind.objectOpen) ids[span.number] = allocateUid();
      }
      final copy = BytesBuilder(copy: false);
      for (final span in spans) {
        final at = span.offset;
        final target = span.kind == HeapSpanKind.reference ? ids[span.number] : null;
        if (span.kind == HeapSpanKind.objectOpen) {
          copy.add(encodeHeapObjectHeader(span.lead, body[at + 1], span.id, ids[span.number]!));
        } else if (target != null) {
          copy.add(encodeHeapRef(span.lead, body[at + 1], target));
        } else {
          copy.add(Uint8List.sublistView(body, at, at + span.length));
        }
      }
      section.splice(object.end, object.end, copy.takeBytes());
      return reloadHeap(heap);
    });
    framed!.dispose();
    return (heap: rebuilt, clone: rebuilt.byId[ids[object.oid]!]!);
  }

  /// Rebuilds [heap] from its section, in its place among the model's diagrams or panels, with
  /// the fonts and types resolved again.
  H reloadHeap<H extends HeapObjectTree>(H heap) {
    if (onCells) {
      final index = heap is BdDiagram ? blockDiagrams.indexOf(heap) : frontPanels.indexOf(heap as FpPanel);
      _reloadFromCells();
      return (heap is BdDiagram ? blockDiagrams[index] : frontPanels[index]) as H;
    }
    final section = sectionOf(heap);
    final H rebuilt;
    switch (heap) {
      case BdDiagram():
        final diagram = buildBlockDiagram(section.bytes, version: heap.version, sectionIndex: heap.sectionIndex);
        blockDiagrams[blockDiagrams.indexOf(heap)] = diagram;
        rebuilt = diagram as H;
      case FpPanel():
        final panel = buildFrontPanel(section.bytes, version: heap.version, sectionIndex: heap.sectionIndex);
        frontPanels[frontPanels.indexOf(heap)] = panel;
        rebuilt = panel as H;
      default:
        throw ArgumentError.value(heap, 'heap', 'not a diagram or panel');
    }
    if (fontTable case final fonts?) _resolveFonts(rebuilt, fonts);
    reloadTypes();
    return rebuilt;
  }

  CellPlace _placeOf(HeapObjectTree heap, HeapObject object) {
    final tag = heap is BdDiagram ? BlockTag.bdhb.tag : BlockTag.fphb.tag;
    final places = _cells.heap(tag, heap.sectionIndex).places;
    final at = heap.objects.indexOf(object);
    if (at < 0 || at >= places.length || places[at].object.oid != object.oid) {
      throw StateError('object ${object.oid} has no place in the current version of its heap');
    }
    return places[at];
  }

  void _reloadFromCells() {
    final fresh = _buildWith(_cells.serialize(mode: CellEmitMode.inflated), CellSource.heaps);
    _reloads.add(fresh);
    blockDiagrams.setAll(0, fresh.blockDiagrams);
    frontPanels.setAll(0, fresh.frontPanels);
  }

  /// Moves every heap offset after [at] by [delta], after a splice there.
  void _shiftHeap(HeapObjectTree heap, int at, int delta) {
    if (delta == 0) return;
    for (final object in heap.objects) {
      object.shiftOffsets(at, delta);
    }
  }

  /// Rebuilds what the type pool decides, after `VCTP` changed: [types], every heap object's
  /// resolved type, [connectorPaneType] and [paneTerminals].
  void reloadTypes() {
    final pool = _typePool();
    types = pool?.types ?? const <ViType>[];
    for (final heap in heaps) {
      for (final object in heap.madeObjects) {
        object.resolvedType = null;
      }
    }
    final dataSpace = ViDataSpaceTypes(
      pool: types,
      table: pool?.topLevelIndices ?? const [],
      typeIndexBase: _heapTypeIndexBase(),
    );
    resolveDataSpaceTypes(blockDiagrams, frontPanels, dataSpace);
    connectorPaneType = _view(BlockTag.conp, ViConnectorPane.new, ViConnectorPane.ofSection)?.typeIn(pool);
    paneTerminals = connectorPaneTerminals(
      paneType: connectorPaneType,
      panels: frontPanels,
      map: _view(BlockTag.cpmp, ViConnectorPaneMap.new, ViConnectorPaneMap.ofSection),
      panelType: _view(BlockTag.fptd, ViFrontPanelType.new, ViFrontPanelType.ofSection),
      pool: pool,
    );
  }

  ViSection? _loadedSection(ViSectionBuffer buffer) {
    if (!buffer.isLoaded) return null;
    for (final loaded in doc?.sections ?? const <ViSection>[]) {
      if (loaded.tag == buffer.tag && loaded.index == buffer.index) return loaded;
    }
    return null;
  }

  ViTypePool? _typePool() {
    final buffer = section(BlockTag.vctp.tag);
    if (buffer == null) return null;
    return switch (_loadedSection(buffer)) {
      final loaded? => ViTypePool.ofSection(loaded),
      null => ViTypePool(buffer.bytes),
    };
  }

  int? _heapTypeIndexBase() {
    final buffer = section(BlockTag.dthp.tag);
    if (buffer == null) return null;
    try {
      final heap = switch (_loadedSection(buffer)) {
        final loaded? => ViDataTypeHeap.ofSection(loaded),
        null => ViDataTypeHeap(buffer.bytes),
      };
      return heap is ViDataTypeHeapCompact ? heap.viTypeIndexBase : null;
    } on ViFormatException {
      return null;
    }
  }

  /// The block [tag]'s first section decoded by [decode], null without one.
  T? _view<T>(BlockTag tag, T Function(Uint8List) decode, T Function(ViSection) ofSection) {
    final buffer = section(tag.tag);
    if (buffer == null) return null;
    return switch (_loadedSection(buffer)) {
      final loaded? => ofSection(loaded),
      null => decode(buffer.bytes),
    };
  }

  final ViFontTable? fontTable;
}

ViFontTable? _fontTableOf(ViSection section) {
  try {
    return ViFontTable.ofSection(section);
  } on ViFormatException {
    return null;
  }
}

void _resolveFonts(HeapObjectTree heap, ViFontTable fonts) {
  for (final object in heap.whereRow(
    (t, row) => t.object.detail[row] >= 0 && t.objectDetail.textRunsCount[t.object.detail[row]] != 0,
  )) {
    object.labelFont = fonts.entryForRunFontId(object.textStyleRuns.first.fontId);
  }
}

/// Decodes every section of a VI and builds its [ViModel], which [ViModel.serialize] writes
/// back into [viBytes]'s container.
ViModel buildViModel(Uint8List viBytes) => _buildWith(viBytes, viModelBuilder.cells);

ViModel _buildWith(Uint8List viBytes, CellSource? source) {
  final doc = ViDoc.parse(viBytes, heaps: source == null);
  return viModelOf(
    doc,
    subViNames: subViNamesOf(doc.sections),
    tables: source == null ? null : cellHeapTables(doc, source),
  );
}

enum ViModelBuilder {
  tables(null),
  cellHeaps(CellSource.heaps),
  cellImage(CellSource.image);

  const ViModelBuilder(this.cells);

  final CellSource? cells;

  static const String environment = 'LABWRIGHT_MODEL_BUILDER';
}

ViModelBuilder viModelBuilder =
    ViModelBuilder.values.asNameMap()[Platform.environment[ViModelBuilder.environment]] ?? ViModelBuilder.tables;

/// The model over [decoded], see [ViDoc.ofSections].
ViModel buildViModelFromDecoded(Iterable<ViSection> decoded, {List<String> subViNames = const <String>[]}) =>
    viModelOf(ViDoc.ofSections(decoded), subViNames: subViNames);

ViModel viModelOf(ViDoc doc, {List<String> subViNames = const <String>[], DocTables? tables}) {
  tables ??= doc.tables.fork();
  final sections = doc.sections;
  final ver = versionFromSections(sections);
  final blockDiagrams = <BdDiagram>[], frontPanels = <FpPanel>[];
  for (var heap = 0; heap < tables.heap.length; heap++) {
    switch (HeapKind.of(tables.heap.kind[heap])) {
      case HeapKind.blockDiagram:
        blockDiagrams.add(blockDiagramOfHeap(tables, heap, version: ver.version));
      case HeapKind.frontPanel:
        frontPanels.add(frontPanelOfHeap(tables, heap, version: ver.version));
    }
  }
  final ftab = sections.where((s) => s.tag == BlockTag.ftab.tag).firstOrNull;
  final fontTable = ftab == null ? null : _fontTableOf(ftab);
  if (fontTable != null) {
    for (final heap in <HeapObjectTree>[...blockDiagrams, ...frontPanels]) {
      _resolveFonts(heap, fontTable);
    }
  }
  return ViModel(
    sections: [
      for (final section in sections)
        ViSectionBuffer(
          section.tag,
          section.index,
          section.bytes,
          compressed: section.compressed,
          secRel: section.secRel,
        ),
    ],
    doc: doc,
    subViNames: subViNames,
    fontTable: fontTable,
    version: ver.version,
    title: ver.title,
    components: componentsFromDecoded(sections),
    blockDiagrams: blockDiagrams,
    frontPanels: frontPanels,
    onCells: fromCellSummary(tables),
  )..reloadTypes();
}

/// The heap with the most placed objects, or null when none has any.
H? largestHeap<H extends HeapObjectTree>(List<H> heaps) {
  H? best;
  var bestCount = 0;
  for (final heap in heaps) {
    var count = 0;
    for (final object in heap.objects) {
      if (object.hasAbsBounds) count++;
    }
    if (count > bestCount) {
      best = heap;
      bestCount = count;
    }
  }
  return best;
}

/// The glyph LabVIEW paints on a terminal of the type, or null when the type has none.
String? dataTypeGlyph(ViDataType type) => switch (type) {
  ViDataType.i8 => 'I8',
  ViDataType.i16 => 'I16',
  ViDataType.i32 => 'I32',
  ViDataType.i64 => 'I64',
  ViDataType.u8 => 'U8',
  ViDataType.u16 => 'U16',
  ViDataType.u32 => 'U32',
  ViDataType.u64 => 'U64',
  ViDataType.sgl => 'SGL',
  ViDataType.dbl => 'DBL',
  ViDataType.ext => 'EXT',
  ViDataType.complexSgl => 'CSG',
  ViDataType.complexDbl => 'CDB',
  ViDataType.complexExt => 'CXT',
  ViDataType.boolean => 'TF',
  ViDataType.string || ViDataType.cString => 'abc',
  _ => null,
};
