/// What every object of a C4 record heap carries whichever heap it sits in: [HeapObject] reads
/// the columns the heap walk fills ([produceHeaps]), [HeapObjectTree] indexes a heap's objects by
/// oid and parent, [ViTypeKind] is the drawing kind of an object's data and [ViResolvedType]
/// its type once the data-space type map is joined.
library;

import 'dart:typed_data';

import '../blocks/FTAB_font_table.dart';
import '../blocks/VCTP_type_pool.dart';
import '../doc/produce_heap.dart';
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

const _intConvChars = {0x62, 0x64, 0x6f, 0x78, 0x58};

/// The [TypeEvidence] bit a record with [opcode] carries on its own; a format string needs
/// [typeEvidenceOfFormat].
int typeEvidenceOfOpcode(int opcode) {
  if (opcode == HeapOpcode.symbolName.byte) return TypeEvidence.clnNode.bit;
  if (opcode == HeapOpcode.path.byte) return TypeEvidence.path.bit;
  if (opcode == HeapOpcode.stringTable.byte) return TypeEvidence.enumRing.bit;
  return 0;
}

/// The [TypeEvidence] bits the `formatString` payload at [start]..[end] of [bytes] carries.
int typeEvidenceOfFormat(List<int> bytes, [int start = 0, int? end]) {
  end ??= bytes.length;
  var at = start;
  while (at < end && bytes[at] != 0x25) {
    at++;
  }
  for (at++; at < end; at++) {
    final byte = bytes[at];
    if ((byte >= 0x41 && byte <= 0x5a) || (byte >= 0x61 && byte <= 0x7a)) {
      return TypeEvidence.numeric.bit | (_intConvChars.contains(byte) ? TypeEvidence.integerFormat.bit : 0);
    }
  }
  return TypeEvidence.numeric.bit;
}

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
abstract class HeapObject {
  HeapObject.row(this.tables, this.row);

  /// An object of its own, outside any heap.
  HeapObject({required int oid, required int kind, required int offset}) : tables = DocTables(Uint8List(0)), row = 0 {
    final o = tables.object..add();
    o.oid[0] = oid;
    o.classCode[0] = kind;
    o.offset[0] = offset;
    o.parent[0] = -1;
    o.payload[0] = -1;
  }

  final DocTables tables;

  final int row;

  /// Position in the heap's object list, heap order; the tree assigns it.
  int index = 0;

  bool _has(ObjectField field) => tables.object.present[row] & field.bit != 0;

  int? _get(ObjectField field, Uint32List column) => _has(field) ? column[row] : null;

  void _set(ObjectField field, Uint32List column, int? value) {
    if (value == null) {
      tables.object.present[row] &= ~field.bit;
    } else {
      column[row] = value;
      tables.object.present[row] |= field.bit;
    }
  }

  String _string(int at, int length) => String.fromCharCodes(tables.strings, at, at + length);

  /// The object id the header declares; references name objects by it.
  int get oid => tables.object.oid[row];

  /// The class code the header declares, also when no class names it.
  int get kind => tables.object.classCode[row];

  /// Byte offset of the object header in the heap body.
  int get offset => tables.object.offset[row];
  set offset(int value) => tables.object.offset[row] = value;

  /// Where the object's records end: after its closing group, or the body's end when the walk
  /// left it open.
  int get end => tables.object.end[row];
  set end(int value) => tables.object.end[row] = value;

  /// Offset of the bounds record's payload, its four `i16`s, when the object has one.
  int? get boundsOffset => _get(ObjectField.boundsRecord, tables.object.boundsOffset);
  set boundsOffset(int? value) => _set(ObjectField.boundsRecord, tables.object.boundsOffset, value);

  /// Offset of the label record, header included, when the object has one, and its length.
  int? get labelOffset => _get(ObjectField.labelRecord, tables.object.labelOffset);
  set labelOffset(int? value) => _set(ObjectField.labelRecord, tables.object.labelOffset, value);

  int get labelLength => tables.object.labelLength[row];
  set labelLength(int value) => tables.object.labelLength[row] = value;

  /// The bounds record, relative to the parent object's origin.
  HeapRect? get bounds {
    final o = tables.object;
    return _has(ObjectField.bounds)
        ? HeapRect(
            top: o.boundsTop[row],
            left: o.boundsLeft[row],
            bottom: o.boundsBottom[row],
            right: o.boundsRight[row],
          )
        : null;
  }

  set bounds(HeapRect? rect) {
    final o = tables.object;
    if (rect == null) {
      o.present[row] &= ~ObjectField.bounds.bit;
      return;
    }
    o.boundsTop[row] = rect.top;
    o.boundsLeft[row] = rect.left;
    o.boundsBottom[row] = rect.bottom;
    o.boundsRight[row] = rect.right;
    o.present[row] |= ObjectField.bounds.bit;
  }

  bool get hasAbsBounds => _has(ObjectField.absBounds);

  /// [bounds] shifted by every ancestor's origin; null for objects without a bounds record.
  HeapRect? get absBounds {
    final o = tables.object;
    return _has(ObjectField.absBounds)
        ? HeapRect(
            top: o.absBoundsTop[row],
            left: o.absBoundsLeft[row],
            bottom: o.absBoundsBottom[row],
            right: o.absBoundsRight[row],
          )
        : null;
  }

  set absBounds(HeapRect? rect) {
    final o = tables.object;
    if (rect == null) {
      o.present[row] &= ~ObjectField.absBounds.bit;
      return;
    }
    o.absBoundsTop[row] = rect.top;
    o.absBoundsLeft[row] = rect.left;
    o.absBoundsBottom[row] = rect.bottom;
    o.absBoundsRight[row] = rect.right;
    o.present[row] |= ObjectField.absBounds.bit;
  }

  /// Moves [absBounds], when the object has them, down by [dTop] and right by [dLeft].
  void shiftAbsBounds(int dTop, int dLeft) {
    final o = tables.object;
    o.absBoundsTop[row] += dTop;
    o.absBoundsBottom[row] += dTop;
    o.absBoundsLeft[row] += dLeft;
    o.absBoundsRight[row] += dLeft;
  }

  /// The enclosing object, null for a root.
  int? get parentOid {
    final parent = tables.object.parent[row];
    return parent < 0 ? null : tables.object.oid[parent];
  }

  /// Names the enclosing object through a row of its own that carries only [oid].
  set parentOid(int? oid) {
    final o = tables.object;
    if (oid == null) {
      o.parent[row] = -1;
      return;
    }
    final stub = o.add();
    o.oid[stub] = oid;
    o.parent[row] = stub;
  }

  static const int _labelRead = 1, _helpTextRead = 2, _itemsRead = 4, _textRunsRead = 8;

  int _read = 0;

  String? _label;

  /// The caption record, else the `shortText` attribute, else for a node the first child label.
  String? get label {
    if (_read & _labelRead == 0) {
      _read |= _labelRead;
      final o = tables.object;
      if (_has(ObjectField.label)) _label = _string(o.labelAt[row], o.labelLen[row]);
    }
    return _label;
  }

  set label(String? text) {
    _read |= _labelRead;
    _label = text;
  }

  List<List<int>?>? _refsByKind;

  bool _refsRead = false;

  List<List<int>?>? get _refs {
    if (_refsRead) return _refsByKind;
    _refsRead = true;
    final o = tables.object, ref = tables.ref;
    for (var at = o.refsFirst[row], end = at + o.refsCount[row]; at < end; at++) {
      addRef(HeapRefKind.fromRaw(ref.kind[at]), ref.target[at]);
    }
    return _refsByKind;
  }

  /// Targets of the object's references of [kind], in record order; null when it has none.
  List<int>? refsOf(HeapRefKind kind) => _refs?[kind.index];

  void addRef(HeapRefKind kind, int target) {
    _refsRead = true;
    final byKind = _refsByKind ??= List<List<int>?>.filled(HeapRefKind.values.length, null);
    (byKind[kind.index] ??= <int>[]).add(target);
  }

  /// Targets of the object's `childRef` references, in record order; a signal's are its endpoints.
  List<int> get refs => refsOf(HeapRefKind.childRef) ?? const <int>[];

  /// The `childRef` and `dcoRef` targets together.
  Iterable<int> get memberOids => <int>{...?refsOf(HeapRefKind.childRef), ...?refsOf(HeapRefKind.dcoRef)};

  /// The number of size records ([HeapOpcode.size]) the object carries.
  int get termCount => tables.object.termCount[row];
  set termCount(int value) => tables.object.termCount[row] = value;

  List<({int start, int fontId})> _textStyleRuns = const [];

  // TODO: a font run's colour record (raw 0x029) is not captured.
  /// The font runs of the object's text: each starts at a character index and names an `FTAB`
  /// font id.
  List<({int start, int fontId})> get textStyleRuns {
    if (_read & _textRunsRead == 0) {
      _read |= _textRunsRead;
      final o = tables.object, runs = tables.textRun;
      final first = o.textRunsFirst[row], count = o.textRunsCount[row];
      if (count != 0) {
        _textStyleRuns = [
          for (var at = first; at < first + count; at++) (start: runs.start[at], fontId: runs.fontId[at]),
        ];
      }
    }
    return _textStyleRuns;
  }

  /// The `FTAB` entry of the label's first font run, set by the model once the font table is read.
  ViFontEntry? labelFont;

  bool get labelIsBold => labelFont?.isBold ?? false;

  ViTypeKind? _typeKind;

  /// What the object's records say of its data, until the data-space join names its type.
  ViTypeKind get typeKind => _typeKind ?? inferTypeKind(tables.object.typeEvidence[row]);
  set typeKind(ViTypeKind kind) => _typeKind = kind;

  List<String> _items = const [];

  /// Enum or ring item names from the string table record, copied up to the owning control.
  List<String> get items {
    if (_read & _itemsRead == 0) {
      _read |= _itemsRead;
      final o = tables.object, items = tables.item;
      final first = o.itemsFirst[row], count = o.itemsCount[row];
      if (count != 0) {
        _items = [for (var at = first; at < first + count; at++) _string(items.textAt[at], items.textLen[at])];
      }
    }
    return _items;
  }

  set items(List<String> names) {
    _read |= _itemsRead;
    _items = names;
  }

  String? _helpText;

  /// The description record, copied up to the nearest bounded ancestor when the object has no bounds.
  String? get helpText {
    if (_read & _helpTextRead == 0) {
      _read |= _helpTextRead;
      final o = tables.object;
      if (_has(ObjectField.helpText)) _helpText = _string(o.helpTextAt[row], o.helpTextLen[row]);
    }
    return _helpText;
  }

  set helpText(String? text) {
    _read |= _helpTextRead;
    _helpText = text;
  }

  /// The `cosmColorB` word of a label, read as a mode word: `0x20` centres the text, `0x800000`
  /// widens the text inset.
  int? get labelModeWord => _get(ObjectField.labelModeWord, tables.object.labelModeWord);

  bool get labelJustifyCenter => ((labelModeWord ?? 0) & 0x20) != 0;

  /// The inset between a label's box and its text, in pixels.
  int get labelTextInset => ((labelModeWord ?? 0) & 0x800000) != 0 ? 2 : 1;

  /// The displayed element index of an array container, from its array index group.
  int? get arrayIndex => _get(ObjectField.arrayIndex, tables.object.arrayIndex);

  /// The `formatStyle` attribute of a numeric display, a `%` format string.
  String? get displayFormat {
    final o = tables.object;
    return _has(ObjectField.displayFormat) ? _string(o.displayFormatAt[row], o.displayFormatLen[row]) : null;
  }

  /// The `backgroundColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get bgRgb => _get(ObjectField.bgRgb, tables.object.bgRgb);
  set bgRgb(int? rgb) => _set(ObjectField.bgRgb, tables.object.bgRgb, rgb);

  /// The `fgColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get fgRgb => _get(ObjectField.fgRgb, tables.object.fgRgb);
  set fgRgb(int? rgb) => _set(ObjectField.fgRgb, tables.object.fgRgb, rgb);

  /// The `contentColor` attribute as `0xRRGGBB`; null when absent or transparent.
  int? get contentRgb => _get(ObjectField.contentRgb, tables.object.contentRgb);
  set contentRgb(int? rgb) => _set(ObjectField.contentRgb, tables.object.contentRgb, rgb);

  /// The `structColor` attribute of a block-diagram object or the `borderColor` attribute of a
  /// front-panel one, as `0xRRGGBB`; null when absent or transparent.
  int? get chromeRgb => _get(ObjectField.chromeRgb, tables.object.chromeRgb);
  set chromeRgb(int? rgb) => _set(ObjectField.chromeRgb, tables.object.chromeRgb, rgb);

  /// The `objFlags` attribute; [ViObjFlag] names the decoded bits.
  int? get objFlags => _get(ObjectField.objFlags, tables.object.objFlags);
  set objFlags(int? flags) => _set(ObjectField.objFlags, tables.object.objFlags, flags);

  /// Whether every bit of [flag] is set in [objFlags].
  bool hasFlag(ViObjFlag flag) => ((objFlags ?? 0) & flag.mask) == flag.mask;

  /// The `typeDescIndex` attribute: an index into the data-space type map.
  int? get typeDescIdx => _get(ObjectField.typeDescIdx, tables.object.typeDescIdx);
  set typeDescIdx(int? index) => _set(ObjectField.typeDescIdx, tables.object.typeDescIdx, index);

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
  HeapObjectsByOid(this._objects) : _slotByOid = Int32List(_oidCount(_objects)) {
    for (var i = 0; i < _objects.length; i++) {
      final oid = _objects[i].oid;
      if (_slotByOid[oid] != 0) throw ViFormatException('heap declares oid $oid twice');
      _slotByOid[oid] = i + 1;
    }
  }

  static int _oidCount(List<HeapObject> objects) {
    var top = -1;
    for (final object in objects) {
      if (object.oid > top) top = object.oid;
    }
    return top + 1;
  }

  final List<T> _objects;

  /// One past the object's position in [_objects]; zero where no object has the oid.
  final Int32List _slotByOid;

  T? operator [](int? oid) {
    if (oid == null || oid < 0 || oid >= _slotByOid.length) return null;
    final slot = _slotByOid[oid];
    return slot == 0 ? null : _objects[slot - 1];
  }
}

/// The objects of one heap section, indexed by oid and parent.
abstract class HeapObjectTree<T extends HeapObject> {
  HeapObjectTree({required this.objects, this.version, this.sectionIndex = 0})
    : byId = HeapObjectsByOid(objects),
      _childrenOf = List<List<T>?>.filled(objects.length, null) {
    for (var i = 0; i < objects.length; i++) {
      objects[i].index = i;
    }
    for (final object in objects) {
      final parent = parentOf(object);
      if (parent != null) (_childrenOf[parent.index] ??= <T>[]).add(object);
    }
  }

  /// The section's index among its block's sections.
  final int sectionIndex;

  /// The saving LabVIEW version as `major.minor`, when the caller knows it.
  final String? version;

  /// Every object in heap order.
  final List<T> objects;

  final HeapObjectsByOid<T> byId;

  final List<List<T>?> _childrenOf;

  /// The object [object]'s [HeapObject.parentOid] names, null for a root.
  T? parentOf(T object) {
    final parentOid = object.parentOid;
    return parentOid == null ? null : byId[parentOid];
  }

  /// The objects whose [HeapObject.parentOid] is [object]'s oid, in heap order.
  List<T> childrenOf(T object) => _childrenOf[object.index] ?? const [];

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
}

/// The views of heap [heapRow]'s objects, in heap order.
List<T> heapObjects<T extends HeapObject>(DocTables tables, int heapRow, T Function(DocTables tables, int row) view) {
  final first = tables.heap.objectsFirst[heapRow];
  return List<T>.generate(tables.heap.objectsCount[heapRow], (i) => view(tables, first + i), growable: false);
}

/// Help text without its `<tag>` markup and runs of spaces.
String stripHelpMarkup(String helpText) {
  final out = helpText.replaceAll(_helpMarkupTag, '').replaceAll(_interiorSpaces, ' ').trim();
  return out.isEmpty ? helpText.trim() : out;
}

final RegExp _helpMarkupTag = RegExp(r'<\s*/?\s*[A-Za-z][A-Za-z0-9]*\s*>');
final RegExp _interiorSpaces = RegExp(r'[ \t]{2,}');
