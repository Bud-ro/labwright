/// What every object of a C4 record heap carries whichever heap it sits in: [HeapObject] reads
/// the columns the heap walk fills, [HeapObjectTree] indexes a heap's objects by
/// oid and parent, [ViTypeKind] is the drawing kind of an object's data and [ViResolvedType]
/// its type once the data-space type map is joined.
library;

import 'dart:collection';
import 'dart:typed_data';

import '../block_derived.dart';
import '../blocks/VCTP_type_pool.dart';
import '../generated/block_views.dart';
import '../generated/doc_tables.dart';
import '../viparse.dart';
import 'heap.dart';
import 'obj_flags.dart';

/// The broad data type of an object or wire; [inferTypeKind] guesses it from the object's
/// records and the data-space join replaces the guess with the pool type's kind.
enum ViTypeKind {
  /// A signed or unsigned integer.
  numericInt,

  /// A floating-point or complex number.
  numericFloat,

  /// An enum or ring.
  enumRing,

  /// A file-system path.
  path,

  /// A Call Library node's symbol.
  clnNode,

  /// A string.
  string,

  /// A boolean.
  boolean,

  /// A cluster.
  cluster,

  /// An array of any element type.
  array,

  /// A refnum.
  refnum,

  /// Not established.
  unknown,
}

/// The drawing kind of a data type, or null for one the diagram does not classify.
ViTypeKind? typeKindOfDataType(ViDataType type) => switch (type) {
  ViDataType.i8 ||
  ViDataType.i16 ||
  ViDataType.i32 ||
  ViDataType.i64 ||
  ViDataType.u8 ||
  ViDataType.u16 ||
  ViDataType.u32 ||
  ViDataType.u64 => ViTypeKind.numericInt,
  ViDataType.sgl ||
  ViDataType.dbl ||
  ViDataType.ext ||
  ViDataType.complexSgl ||
  ViDataType.complexDbl ||
  ViDataType.complexExt => ViTypeKind.numericFloat,
  ViDataType.enumU8 || ViDataType.enumU16 || ViDataType.enumU32 => ViTypeKind.enumRing,
  ViDataType.boolean => ViTypeKind.boolean,
  ViDataType.string || ViDataType.cString || ViDataType.pascalString || ViDataType.subString => ViTypeKind.string,
  ViDataType.path => ViTypeKind.path,
  ViDataType.cluster => ViTypeKind.cluster,
  ViDataType.array || ViDataType.subArray || ViDataType.arrayDataPointer => ViTypeKind.array,
  ViDataType.refnum => ViTypeKind.refnum,
  _ => null,
};

/// The type kind the [TypeEvidence] bits in [evidence] support, strongest first.
ViTypeKind inferTypeKind(int evidence) {
  if (evidence & TypeEvidence.clnNode.bit != 0) return ViTypeKind.clnNode;
  if (evidence & TypeEvidence.path.bit != 0) return ViTypeKind.path;
  if (evidence & TypeEvidence.enumRing.bit != 0) return ViTypeKind.enumRing;
  if (evidence & TypeEvidence.numeric.bit != 0) {
    return evidence & TypeEvidence.integerFormat.bit != 0 ? ViTypeKind.numericInt : ViTypeKind.numericFloat;
  }
  return ViTypeKind.unknown;
}

/// An object's pool type once its `typeDescIndex` is resolved: the type, the element type when
/// it is an array, and the member types when it or its element is a cluster; each also seen
/// through any typedef as [base], [elementBase], [baseMembers] and [elementBaseMembers].
class ViResolvedType {
  const ViResolvedType({
    required this.type,
    ViType? base,
    this.elementType,
    this.elementBase,
    this.members = const [],
    this.baseMembers = const [],
    this.elementMembers = const [],
    this.elementBaseMembers = const [],
  }) : base = base ?? type;

  /// [type] with its element and members read out of [pool], as stored and through typedefs.
  factory ViResolvedType.inPool(ViType type, List<ViType> pool) {
    final base = typedefBase(type);
    ViType? elementType, elementBase;
    var elementMembers = const <ViType>[], elementBaseMembers = const <ViType>[];
    if (type case ViArrayType(:final elementIndex) when elementIndex < pool.length) {
      elementType = pool[elementIndex];
      if (elementType.kind == ViDataType.cluster) elementMembers = clusterFields(elementType, pool);
    }
    if (base case ViArrayType(:final elementIndex) when elementIndex < pool.length) {
      elementBase = typedefBase(pool[elementIndex]);
      if (elementBase.kind == ViDataType.cluster) elementBaseMembers = clusterBaseFields(elementBase, pool);
    }
    return ViResolvedType(
      type: type,
      base: base,
      elementType: elementType,
      elementBase: elementBase,
      members: type.kind == ViDataType.cluster ? clusterFields(type, pool) : const [],
      baseMembers: base.kind == ViDataType.cluster ? clusterBaseFields(base, pool) : const [],
      elementMembers: elementMembers,
      elementBaseMembers: elementBaseMembers,
    );
  }

  /// The pool entry itself, a typedef included.
  final ViType type;

  /// [type] with any typedef unwound to the type it defines.
  final ViType base;

  final ViType? elementType;

  /// [elementType] with any typedef unwound.
  final ViType? elementBase;

  final List<ViType> members;

  /// The members of [base], each with any typedef unwound.
  final List<ViType> baseMembers;

  final List<ViType> elementMembers;

  /// The members of [elementBase], each with any typedef unwound.
  final List<ViType> elementBaseMembers;

  ViDataType get kind => type.kind;

  /// The kind of [base].
  ViDataType get baseKind => base.kind;

  /// The pool type's label, trimmed; null when it has none.
  String? get name {
    final label = type.label?.trim();
    return label == null || label.isEmpty ? null : label;
  }
}

/// One object of a record heap: a view of row [row] of [tables]' `object` table, with what the
/// passes after the walk add. Unset fields are null, zero or empty. Coordinates are in pixels;
/// [bounds] is relative to the parent's origin and [absBounds] to the heap's.
const int _handBuiltParentRow = 1;

DocTables handBuiltTables() => DocTables(
  object: ObjectTable(_handBuiltParentRow + 1),
  objectBounds: ObjectBoundsTable(1),
  objectColor: ObjectColorTable(1),
  objectDetail: ObjectDetailTable(1),
  bdConstant: BdConstantTable(1),
  bdFrames: BdFramesTable(1),
  bdSignal: BdSignalTable(1),
  bdPrimitive: BdPrimitiveTable(1),
  bdForeignCall: BdForeignCallTable(1),
  fpNumericRange: FpNumericRangeTable(1),
  fpGraph: FpGraphTable(1),
);

abstract class HeapObject {
  HeapObject.row(this.tables, this.row);
  HeapObject({required int oid, required int kind, required int offset}) : tables = handBuiltTables(), row = 0 {
    final o = tables.object;
    o.oid[0] = oid;
    o.classCode[0] = kind;
    o.offset[0] = offset;
    o.parent[0] = -1;
    o.payload[0] = -1;
    o.bounds[0] = -1;
  }
  final DocTables tables;
  final int row;

  /// Position in the heap's object list, heap order; the tree assigns it.
  int index = 0;
  bool _noBounds = false, _noAbsBounds = false;
  bool get _isHandBuilt => tables.heap.length == 0;
  bool _has(ObjectField field) => tables.object.present[row] & field.bit != 0;
  int? _get(ObjectField field, Uint32List column) => _has(field) ? column[row] : null;
  void _set(ObjectField field, Uint32List Function(ObjectTable) column, int? value) {
    final o = tables.object..detach();
    if (value == null) {
      o.present[row] &= ~field.bit;
    } else {
      column(o)[row] = value;
      o.present[row] |= field.bit;
    }
  }

  int? _color(ObjectColorField field, Uint32List column) {
    final at = tables.object.color[row];
    return at >= 0 && tables.objectColor.present[at] & field.bit != 0 ? column[at] : null;
  }

  void _setColor(ObjectColorField field, Uint32List Function(ObjectColorTable) column, int? rgb) {
    final at = tables.object.color[row];
    if (at < 0) {
      if (rgb == null) return;
      throw StateError('object $oid has no colour row to write');
    }
    final colors = tables.objectColor..detach();
    if (rgb == null) {
      colors.present[at] &= ~field.bit;
    } else {
      column(colors)[at] = rgb;
      colors.present[at] |= field.bit;
    }
  }

  bool _hasDetail(ObjectDetailField field) {
    final at = tables.object.detail[row];
    return at >= 0 && tables.objectDetail.present[at] & field.bit != 0;
  }

  int? _detail(ObjectDetailField field, Uint32List column) =>
      _hasDetail(field) ? column[tables.object.detail[row]] : null;

  /// The object id the header declares; references name objects by it.
  int get oid => tables.object.oid[row];

  /// The class code the header declares, also when no class names it.
  int get kind => tables.object.classCode[row];

  /// Byte offset of the object header in the heap body.
  int get offset => tables.object.offset[row];

  /// Where the object's records end: after its closing group, or the body's end when the walk
  /// left it open.
  int get end => tables.object.end[row];

  /// Offset of the bounds record's payload, its four `i16`s, when the object has one.
  int? get boundsOffset {
    final at = tables.object.bounds[row], offsets = tables.objectBounds.offset;
    return at < 0 || _noBounds || offsets.isEmpty ? null : offsets[at];
  }

  /// Offset of the label record, header included, when the object has one, and its length.
  int? get labelOffset {
    final offsets = tables.objectDetail.labelOffset;
    return offsets.isEmpty ? null : _detail(ObjectDetailField.labelRecord, offsets);
  }

  int get labelLength => _detail(ObjectDetailField.labelRecord, tables.objectDetail.labelLength) ?? 0;
  bool get hasLabelRecord => _hasDetail(ObjectDetailField.labelRecord);
  set labelLength(int value) {
    final at = tables.object.detail[row];
    if (at < 0) throw StateError('object $oid has no label record');
    (tables.objectDetail..detach()).labelLength[at] = value;
  }

  void shiftOffsets(int at, int delta) {
    final o = tables.object..detach();
    if (o.offset[row] > at) o.offset[row] += delta;
    if (o.end[row] > at) o.end[row] += delta;
    final bounds = o.bounds[row];
    if (bounds >= 0 && tables.objectBounds.offset[bounds] > at) {
      (tables.objectBounds..detach()).offset[bounds] += delta;
    }
    if (labelOffset case final label? when label > at) {
      (tables.objectDetail..detach()).labelOffset[o.detail[row]] += delta;
    }
  }

  int _boundsRowToWrite() {
    final at = tables.object.bounds[row];
    if (at >= 0) return at;
    if (!_isHandBuilt) throw StateError('object $oid has no bounds record');
    _noBounds = _noAbsBounds = true;
    return tables.object.bounds[row] = 0;
  }

  /// The bounds record, relative to the parent object's origin.
  HeapRect? get bounds {
    final at = tables.object.bounds[row];
    if (at < 0 || _noBounds) return null;
    final b = tables.objectBounds;
    return HeapRect(top: b.boundsTop[at], left: b.boundsLeft[at], bottom: b.boundsBottom[at], right: b.boundsRight[at]);
  }

  set bounds(HeapRect? rect) {
    if (rect == null) {
      _noBounds = true;
      return;
    }
    final at = _boundsRowToWrite();
    final b = tables.objectBounds..detach();
    b.boundsTop[at] = rect.top;
    b.boundsLeft[at] = rect.left;
    b.boundsBottom[at] = rect.bottom;
    b.boundsRight[at] = rect.right;
    _noBounds = false;
  }

  bool get hasAbsBounds => tables.object.bounds[row] >= 0 && !_noAbsBounds;

  /// [bounds] shifted by every ancestor's origin; null for objects without a bounds record.
  HeapRect? get absBounds {
    final at = tables.object.bounds[row];
    if (at < 0 || _noAbsBounds) return null;
    final b = tables.objectBounds;
    return HeapRect(
      top: b.absBoundsTop[at],
      left: b.absBoundsLeft[at],
      bottom: b.absBoundsBottom[at],
      right: b.absBoundsRight[at],
    );
  }

  set absBounds(HeapRect? rect) {
    if (rect == null) {
      _noAbsBounds = true;
      return;
    }
    final at = _boundsRowToWrite();
    final b = tables.objectBounds..detach();
    b.absBoundsTop[at] = rect.top;
    b.absBoundsLeft[at] = rect.left;
    b.absBoundsBottom[at] = rect.bottom;
    b.absBoundsRight[at] = rect.right;
    _noAbsBounds = false;
  }

  /// The `termBounds` attribute of a block-diagram object: a terminal's box relative to the
  /// nearest bounded ancestor's origin.
  HeapRect? get termBounds {
    final o = tables.object;
    return _has(ObjectField.termBounds)
        ? HeapRect(
            top: o.termBoundsTop[row],
            left: o.termBoundsLeft[row],
            bottom: o.termBoundsBottom[row],
            right: o.termBoundsRight[row],
          )
        : null;
  }

  void shiftAbsBounds(int dTop, int dLeft) {
    final at = tables.object.bounds[row];
    final b = tables.objectBounds..detach();
    b.absBoundsTop[at] += dTop;
    b.absBoundsBottom[at] += dTop;
    b.absBoundsLeft[at] += dLeft;
    b.absBoundsRight[at] += dLeft;
  }

  /// The enclosing object, null for a root.
  int? get parentOid {
    final parent = tables.object.parent[row];
    return parent < 0 ? null : tables.object.oid[parent];
  }

  set parentOid(int? oid) {
    if (!_isHandBuilt) throw StateError('object ${this.oid} belongs to a heap');
    final o = tables.object;
    if (oid == null) {
      o.parent[row] = -1;
      return;
    }
    o.oid[_handBuiltParentRow] = oid;
    o.parent[row] = _handBuiltParentRow;
  }

  /// The caption record, else the `shortText` attribute, else for a node the first child label.
  late String? label = _hasDetail(ObjectDetailField.label)
      ? tables.text(
          tables.objectDetail.labelAt[tables.object.detail[row]],
          tables.objectDetail.labelLen[tables.object.detail[row]],
        )
      : null;
  int get _refsFirst => row == 0 ? 0 : tables.object.refsEnd[row - 1];
  late List<List<int>?>? _refsByKind = _readRefs();
  List<List<int>?>? _readRefs() {
    final ref = tables.ref, first = _refsFirst, end = tables.object.refsEnd[row];
    if (first == end) return null;
    final byKind = List<List<int>?>.filled(HeapRefKind.values.length, null);
    for (var at = first; at < end; at++) {
      (byKind[HeapRefKind.fromRaw(ref.kind[at]).index] ??= <int>[]).add(ref.target[at]);
    }
    return byKind;
  }

  /// Targets of the object's references of [kind], in record order; null when it has none.
  List<int>? refsOf(HeapRefKind kind) => _refsByKind?[kind.index];
  int? firstRefOf(HeapRefKind kind) {
    if (_isHandBuilt) return refsOf(kind)?.first;
    final ref = tables.ref;
    for (var at = _refsFirst, end = tables.object.refsEnd[row]; at < end; at++) {
      if (HeapRefKind.fromRaw(ref.kind[at]) == kind) return ref.target[at];
    }
    return null;
  }

  void addRef(HeapRefKind kind, int target) {
    if (!_isHandBuilt) throw StateError('object $oid belongs to a heap');
    final byKind = _refsByKind ??= List<List<int>?>.filled(HeapRefKind.values.length, null);
    (byKind[kind.index] ??= <int>[]).add(target);
  }

  /// Targets of the object's `childRef` references, in record order; a signal's are its endpoints.
  List<int> get refs => refsOf(HeapRefKind.childRef) ?? const <int>[];

  /// The `childRef` and `dcoRef` targets together.
  Iterable<int> get memberOids => <int>{...?refsOf(HeapRefKind.childRef), ...?refsOf(HeapRefKind.dcoRef)};

  /// The number of size records ([HeapOpcode.size]) the object carries.
  int get termCount => tables.object.termCount[row];
  set termCount(int value) => (tables.object..detach()).termCount[row] = value;

  // TODO: a font run's colour record (raw 0x029) is not captured.
  /// The font runs of the object's text: each starts at a character index and names an `FTAB`
  /// font id.
  late final List<({int start, int fontId})> textStyleRuns = () {
    final detail = tables.object.detail[row];
    if (detail < 0 || tables.objectDetail.textRunsCount[detail] == 0) return const <({int start, int fontId})>[];
    final first = tables.objectDetail.textRunsFirst[detail];
    return [
      for (var at = first, end = first + tables.objectDetail.textRunsCount[detail]; at < end; at++)
        (start: tables.textRun.start[at], fontId: tables.textRun.fontId[at]),
    ];
  }();

  /// The `FTAB` entry of the label's first font run, set by the model once the font table is read.
  ViFontEntry? labelFont;
  bool get labelIsBold => labelFont?.isBold ?? false;
  late ViTypeKind typeKind = inferTypeKind(tables.object.typeEvidence[row]);

  /// Enum or ring item names from the string table record, copied up to the owning control.
  late List<String> items = () {
    final detail = tables.object.detail[row];
    if (detail < 0 || tables.objectDetail.itemsCount[detail] == 0) return const <String>[];
    final first = tables.objectDetail.itemsFirst[detail];
    return [
      for (var at = first, end = first + tables.objectDetail.itemsCount[detail]; at < end; at++)
        tables.text(tables.item.textAt[at], tables.item.textLen[at]),
    ];
  }();

  /// The description record, copied up to the nearest bounded ancestor when the object has no bounds.
  late String? helpText = _hasDetail(ObjectDetailField.helpText)
      ? tables.text(
          tables.objectDetail.helpTextAt[tables.object.detail[row]],
          tables.objectDetail.helpTextLen[tables.object.detail[row]],
        )
      : null;

  /// The `cosmColorB` word of a label, read as a mode word: `0x20` centres the text, `0x800000`
  /// widens the text inset.
  int? get labelModeWord => _detail(ObjectDetailField.labelModeWord, tables.objectDetail.labelModeWord);
  bool get labelJustifyCenter => ((labelModeWord ?? 0) & 0x20) != 0;

  /// The inset between a label's box and its text, in pixels.
  int get labelTextInset => ((labelModeWord ?? 0) & 0x800000) != 0 ? 2 : 1;

  /// The displayed element index of an array container, from its array index group.
  int? get arrayIndex => _detail(ObjectDetailField.arrayIndex, tables.objectDetail.arrayIndex);

  /// The `formatStyle` attribute of a numeric display, a `%` format string.
  String? get displayFormat {
    if (!_hasDetail(ObjectDetailField.displayFormat)) return null;
    final details = tables.objectDetail, at = tables.object.detail[row];
    return tables.text(details.displayFormatAt[at], details.displayFormatLen[at]);
  }

  /// The `backgroundColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get bgRgb => _color(ObjectColorField.bgRgb, tables.objectColor.bgRgb);
  set bgRgb(int? rgb) => _setColor(ObjectColorField.bgRgb, (colors) => colors.bgRgb, rgb);

  /// The `fgColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get fgRgb => _color(ObjectColorField.fgRgb, tables.objectColor.fgRgb);
  set fgRgb(int? rgb) => _setColor(ObjectColorField.fgRgb, (colors) => colors.fgRgb, rgb);

  /// The `contentColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get contentRgb => _color(ObjectColorField.contentRgb, tables.objectColor.contentRgb);
  set contentRgb(int? rgb) => _setColor(ObjectColorField.contentRgb, (colors) => colors.contentRgb, rgb);

  /// The `structColor` attribute of a block-diagram object or the `borderColor` attribute of a
  /// front-panel one, as `0xRRGGBB`; null when absent or transparent.
  int? get chromeRgb => _color(ObjectColorField.chromeRgb, tables.objectColor.chromeRgb);
  set chromeRgb(int? rgb) => _setColor(ObjectColorField.chromeRgb, (colors) => colors.chromeRgb, rgb);

  /// The `objFlags` attribute; [ViObjFlag] names the decoded bits.
  int? get objFlags => _get(ObjectField.objFlags, tables.object.objFlags);
  set objFlags(int? flags) => _set(ObjectField.objFlags, (o) => o.objFlags, flags);

  /// Whether every bit of [flag] is set in [objFlags].
  bool hasFlag(ViObjFlag flag) => ((objFlags ?? 0) & flag.mask) == flag.mask;

  /// The `typeDescIndex` attribute: an index into the data-space type map.
  int? get typeDescIdx => _get(ObjectField.typeDescIdx, tables.object.typeDescIdx);
  set typeDescIdx(int? index) => _set(ObjectField.typeDescIdx, (o) => o.typeDescIdx, index);

  /// The pool type [typeDescIdx] resolves to, else the one of the object's `dcoRef` target.
  ViResolvedType? resolvedType;
  ViDataType? get dataType => resolvedType?.kind;
  String? get typeName => resolvedType?.name;

  /// Whether the object is a text label.
  bool get isTextLabel;

  /// Whether the object is a typed control body that carries a value.
  bool get isControlTerminal;

  /// Whether the object is a pane: a scrolled viewport whose controls are placed relative to it.
  bool get isPane;
  bool get isLabelHidden => isTextLabel && hasFlag(ViObjFlag.labelHidden);
}

/// Every object of a heap by oid; a heap declares each oid once.
class HeapObjectsByOid<T extends HeapObject> {
  HeapObjectsByOid._(this._objects, this._slotByOid, this._sparseSlotByOid);
  factory HeapObjectsByOid(List<T> objects, {Uint32List? oids, int firstRow = 0}) {
    int oidAt(int i) => oids == null ? objects[i].oid : oids[firstRow + i];
    var top = -1;
    for (var i = 0; i < objects.length; i++) {
      if (oidAt(i) > top) top = oidAt(i);
    }
    final dense = top < _denseOidFloor || top < objects.length * _denseOidsPerObject;
    final slots = dense ? Int32List(top + 1) : null, sparse = dense ? null : <int, int>{};
    for (var i = 0; i < objects.length; i++) {
      final oid = oidAt(i);
      final taken = slots == null ? sparse!.containsKey(oid) : slots[oid] != 0;
      if (taken) throw ViFormatException('heap declares oid $oid twice');
      if (slots == null) {
        sparse![oid] = i + 1;
      } else {
        slots[oid] = i + 1;
      }
    }
    return HeapObjectsByOid._(objects, slots ?? Int32List(0), sparse);
  }
  static const int _denseOidFloor = 1 << 20;
  static const int _denseOidsPerObject = 64;
  final List<T> _objects;

  /// One past the object's position in [_objects]; zero where no object has the oid.
  final Int32List _slotByOid;
  final Map<int, int>? _sparseSlotByOid;
  T? operator [](int? oid) {
    if (oid == null) return null;
    final sparse = _sparseSlotByOid;
    if (sparse != null) {
      final slot = sparse[oid];
      return slot == null ? null : _objects[slot - 1];
    }
    if (oid < 0 || oid >= _slotByOid.length) return null;
    final slot = _slotByOid[oid];
    return slot == 0 ? null : _objects[slot - 1];
  }
}

final class _RowViews<T extends HeapObject> extends ListBase<T> {
  _RowViews(this._tables, this._firstRow, int count, this._view) : _views = List<T?>.filled(count, null);
  final DocTables _tables;
  final int _firstRow;
  final T Function(DocTables tables, int row) _view;
  final List<T?> _views;
  @override
  int get length => _views.length;
  @override
  set length(int length) => throw UnsupportedError('a heap keeps its objects');
  @override
  T operator [](int index) {
    final made = _views[index];
    if (made != null) return made;
    final view = _view(_tables, _firstRow + index)..index = index;
    _views[index] = view;
    return view;
  }

  @override
  void operator []=(int index, T object) => throw UnsupportedError('a heap keeps its objects');
  Iterable<T> get made => _views.whereType<T>();
}

/// The objects of one heap section, indexed by oid and parent.
abstract class HeapObjectTree<T extends HeapObject> {
  HeapObjectTree({required this.objects, this.version, this.sectionIndex = 0})
    : byId = HeapObjectsByOid(objects),
      rows = null,
      firstRow = 0 {
    for (var i = 0; i < objects.length; i++) {
      objects[i].index = i;
    }
  }
  HeapObjectTree.ofHeap(DocTables tables, int heapRow, T Function(DocTables tables, int row) view, {String? version})
    : this._ofRows(
        tables,
        tables.section.index[tables.heap.section[heapRow]],
        _RowViews(tables, tables.heap.objectsFirst[heapRow], tables.heap.objectsCount[heapRow], view),
        tables.heap.objectsFirst[heapRow],
        version,
      );
  HeapObjectTree._ofRows(DocTables tables, this.sectionIndex, this.objects, this.firstRow, this.version)
    : rows = tables,
      byId = HeapObjectsByOid(objects, oids: tables.object.oid, firstRow: firstRow);
  final DocTables? rows;
  final int firstRow;

  /// The section's index among its block's sections.
  final int sectionIndex;

  /// The saving LabVIEW version as `major.minor`, when the caller knows it.
  final String? version;

  /// Every object in heap order.
  final List<T> objects;
  final HeapObjectsByOid<T> byId;
  late final Int32List _parentIndex = () {
    final parents = Int32List(objects.length);
    final rows = this.rows;
    for (var i = 0; i < parents.length; i++) {
      final parent = rows == null
          ? byId[objects[i].parentOid]?.index ?? -1
          : rows.object.parent[firstRow + i] - firstRow;
      parents[i] = parent >= 0 && parent < parents.length ? parent : -1;
    }
    return parents;
  }();
  late final Int32List _childStart = () {
    final start = Int32List(objects.length + 1);
    for (final parent in _parentIndex) {
      if (parent >= 0) start[parent + 1]++;
    }
    for (var i = 0; i < objects.length; i++) {
      start[i + 1] += start[i];
    }
    return start;
  }();
  late final Int32List _childIndex = () {
    final next = Int32List.fromList(_childStart);
    final children = Int32List(next.last);
    for (var i = 0; i < _parentIndex.length; i++) {
      final parent = _parentIndex[i];
      if (parent >= 0) children[next[parent]++] = i;
    }
    return children;
  }();
  late final List<List<T>?> _childrenOf = List.filled(objects.length, null);

  /// The object [object]'s [HeapObject.parentOid] names, null for a root.
  T? parentOf(T object) {
    final parent = _parentIndex[object.index];
    return parent < 0 ? null : objects[parent];
  }

  /// The objects whose [HeapObject.parentOid] is [object]'s oid, in heap order.
  List<T> childrenOf(T object) {
    final index = object.index, start = _childStart[index], end = _childStart[index + 1];
    if (start == end) return const [];
    return _childrenOf[index] ??= List.generate(end - start, (i) => objects[_childIndex[start + i]], growable: false);
  }

  List<T> children(int oid) {
    final object = byId[oid];
    return object == null ? const [] : childrenOf(object);
  }

  /// The nearest of [start] and its ancestors with absolute bounds.
  T? boundedOwnerOf(T start) {
    for (T? object = start; object != null; object = parentOf(object)) {
      if (object.hasAbsBounds) return object;
    }
    return null;
  }

  List<T> whereRow(bool Function(DocTables tables, int row) test) {
    final rows = this.rows, passed = <T>[];
    for (var i = 0; i < objects.length; i++) {
      if (rows == null ? test(objects[i].tables, objects[i].row) : test(rows, firstRow + i)) {
        passed.add(objects[i]);
      }
    }
    return passed;
  }

  void forEachFirstRef(HeapRefKind kind, void Function(T object, int target) action) {
    final rows = this.rows;
    if (rows == null) {
      for (final object in objects) {
        if (object.firstRefOf(kind) case final target?) action(object, target);
      }
      return;
    }
    final o = rows.object, ref = rows.ref, last = firstRow + objects.length - 1;
    if (last < firstRow) return;
    var seen = -1;
    for (var at = firstRow == 0 ? 0 : o.refsEnd[firstRow - 1], end = o.refsEnd[last]; at < end; at++) {
      final owner = ref.owner[at];
      if (owner == seen || HeapRefKind.fromRaw(ref.kind[at]) != kind) continue;
      seen = owner;
      action(objects[owner - firstRow], ref.target[at]);
    }
  }

  Iterable<T> get madeObjects => switch (objects) {
    final _RowViews<T> views => views.made,
    _ => objects,
  };
  Int32List childIndexesOf(int index) => Int32List.sublistView(_childIndex, _childStart[index], _childStart[index + 1]);
  int get textLabelCode;
  int get paneCode;
  bool isControlTerminalCode(int classCode);
}

/// Help text without its `<tag>` markup and runs of spaces.
String stripHelpMarkup(String helpText) {
  final out = helpText.replaceAll(_helpMarkupTag, '').replaceAll(_interiorSpaces, ' ').trim();
  return out.isEmpty ? helpText.trim() : out;
}

final RegExp _helpMarkupTag = RegExp(r'<\s*/?\s*[A-Za-z][A-Za-z0-9]*\s*>');
final RegExp _interiorSpaces = RegExp(r'[ \t]{2,}');
