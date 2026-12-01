/// `VCTP` - VI Type Pool: [ViTypePool]
///
/// Every data type as a descriptor, then the list of top-level types that the heaps, `TM80`,
/// `CONP` and `DFDS` refer to by index. A descriptor is a length word, a flag byte, a type
/// code, a body whose shape the code selects, and, when [ViTypeFlag.label] is set, a Pascal
/// label padded to an even length; the same grammar appears inline in `TM80` and `DTHP` and
/// inside typedefs, where it predates the type pool and omits the property byte of numerics
/// and enums. The section stores the payload in the zlib envelope that [ViSection.bytes]
/// opens; the layout is the inflated body.
///
/// ```text
/// offset  size            field           type                  meaning
/// 0       4               count           u32                   Number of descriptors.
/// 4       …               descriptors     VctpDescriptor[count]
///   +0    2               length          u16                   Bytes of the descriptor.
///   +2    1               flags           u8                    Bit set, see ViTypeFlag.
///   +3    1               typeCode        u8                    See TypeCode and ViDataType.
///   +4    rest            body            u8[]                  Shape selected by typeCode, see the ViType
///                                                               subclasses.
///   +…    …               label           pstr                  After the body when flag 0x40 is set, padded
///                                                               to an even length.
/// …       2               topLevelCount   u16                   Number of top-level types, after the
///                                                               descriptors.
/// …       2·topLevelCount topLevelIndices u16[topLevelCount]    Descriptor index of each top-level type.
/// ```
library;

import 'dart:typed_data';

import '../byte_layout.dart';
import '../byte_record.dart';
import '../doc/vi_doc.dart' show ViDoc, ViSection;
import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import '../viparse.dart';

export '../generated/catalogue.dart' show TypeCode, ViDataType, ViRefnumKind, ViTypeCode;

/// One type descriptor, the grammar `TM80` and `DTHP` reuse inline.
abstract final class VctpDescriptor {
  static const length = U16(0); // Bytes of the descriptor.
  static const flags = U8(2); // Bit set, see [ViTypeFlag].
  static const typeCode = U8(3); // See [TypeCode] and [ViDataType].
  static const body = Bytes(4); // Shape selected by typeCode, see the [ViType] subclasses.
  static const label = PStr(4); // After the body when flag 0x40 is set, padded to an even length.

  static const layout = ByteLayout([length, flags, typeCode, body, label]);
}

/// Bits of a descriptor's flag byte.
enum ViTypeFlag {
  /// `0x40`: a Pascal label follows the body.
  label(0x40);

  const ViTypeFlag(this.mask);

  final int mask;
}

extension ViDataTypeNumeric on ViDataType {
  /// Whether the type is an integer, float, complex or enum scalar.
  bool get isNumeric => switch (this) {
    ViDataType.i8 ||
    ViDataType.i16 ||
    ViDataType.i32 ||
    ViDataType.i64 ||
    ViDataType.u8 ||
    ViDataType.u16 ||
    ViDataType.u32 ||
    ViDataType.u64 => true,
    ViDataType.sgl ||
    ViDataType.dbl ||
    ViDataType.ext ||
    ViDataType.complexSgl ||
    ViDataType.complexDbl ||
    ViDataType.complexExt => true,
    ViDataType.enumU8 || ViDataType.enumU16 || ViDataType.enumU32 => true,
    _ => false,
  };
}

ViDataType? dataTypeOfCode(int code) => switch (ViTypeCode.fromByte(code).kind) {
  ViDataType.unknown => null,
  final kind => kind,
};

const int _descriptorHead = 4;

/// The length word of a string, path or array dimension whose size is not fixed.
const int kViUnboundedLength = 0xffffffff;

Never _faulted(DocTables tables, int pool) => throw ViFormatException(
  'type descriptors: ${TypeFault.of(tables.typePool.fault[pool]).name} at ${tables.typePool.faultAt[pool]}',
);

final class ViTypeRun {
  ViTypeRun._(this._doc, this._pool, this.bytes) {
    if (_tables.typePool.fault[_pool] != TypeFault.none.index) _faulted(_tables, _pool);
  }

  factory ViTypeRun.inline(Uint8List bytes, int at, int count) =>
      ViTypeRun._(ViDoc.ofTypes(bytes, TypeFrame.inlineRun, at: at, count: count), 0, bytes);

  factory ViTypeRun._loose(Uint8List bytes, TypeFrame frame) => ViTypeRun._(ViDoc.ofTypes(bytes, frame), 0, bytes);

  final ViDoc _doc;

  late final DocTables _tables = _doc.tables;

  final int _pool;

  final Uint8List bytes;

  late final List<ViType?> _rows = List<ViType?>.filled(
    _tables.typePool.typesCount[_pool] + _tables.typePool.basesCount[_pool],
    null,
  );

  ViType _typeAt(int row) => _rows[row - _tables.typePool.typesFirst[_pool]] ??= ViType._of(this, row);

  late final List<ViType> types = List.unmodifiable([
    for (var i = 0, first = _tables.typePool.typesFirst[_pool]; i < _tables.typePool.typesCount[_pool]; i++)
      _typeAt(first + i),
  ]);

  int get end => _tables.typePool.descriptorsAt[_pool] + _tables.typePool.descriptorsLen[_pool];

  int get _topLevelCount => _tables.typePool.topLevelCount[_pool];

  int _topLevelIndexAt(int index) => _tables.typeWord.value[_tables.typePool.topLevelFirst[_pool] + index];
}

/// One type descriptor: a view over [bytes] from [offset] for [length] bytes.
///
/// Subclasses expose the body their type code selects. Bytes between the decoded body and
/// the label, or to the end for codes whose body is not decoded, are [undecoded].
sealed class ViType {
  ViType._(this._run, this._row) : kind = ViTypeCode.fromByte(_run._tables.type.code[_row]).kind;

  factory ViType._of(ViTypeRun run, int row) {
    final code = run._tables.type.code[row];
    return switch (TypeShape.of(run._tables.type.shape[row])) {
      TypeShape.empty => switch (code) {
        TypeCode.voidType => ViVoidType._(run, row),
        TypeCode.booleanU16 || TypeCode.boolean => ViBooleanType._(run, row),
        TypeCode.cString => ViStringType._(run, row),
        TypeCode.variant => ViVariantType._(run, row),
        _ => ViPointerType._(run, row),
      },
      TypeShape.numeric => ViNumericType._(run, row),
      TypeShape.enumeration => ViEnumType._(run, row),
      TypeShape.unit => ViUnitType._(run, row),
      TypeShape.string => ViStringType._(run, row),
      TypeShape.tag => ViTagType._(run, row),
      TypeShape.array => ViArrayType._(run, row),
      TypeShape.cluster => ViClusterType._(run, row),
      TypeShape.measureData => ViMeasureDataType._(run, row),
      TypeShape.refnum => ViRefnumType._(run, row),
      TypeShape.pointerTo => ViPointerType._(run, row),
      TypeShape.function => ViFunctionType._(run, row),
      TypeShape.typedef => ViTypedefType._(run, row),
      TypeShape.polyVi => ViPolyViType._(run, row),
      TypeShape.unknown => ViUnknownType._(run, row),
    };
  }

  final ViTypeRun _run;

  final int _row;

  TypeTable get _types => _run._tables.type;

  Uint8List get bytes => _run.bytes;

  int get offset => _types.bytesAt[_row];

  /// The descriptor's extent; for a typedef's inline base this is the remaining bytes, not
  /// the base's own length word.
  int get length => _types.bytesLen[_row];

  int get end => offset + length;

  /// The length word at offset 0, which for a typedef's inline base differs from [length].
  int get declaredLength => ByteData.sublistView(bytes).getUint16(offset + VctpDescriptor.length.offset);

  int get flags => _types.flags[_row];

  int get code => _types.code[_row];

  final ViDataType kind;

  bool get hasLabel => flags & ViTypeFlag.label.mask != 0;

  late final String? _ownLabel = hasLabel ? _text(_types.labelAt[_row], _types.labelLen[_row]) : null;

  String? get label => _ownLabel;

  int get _labelStart => hasLabel ? _types.labelAt[_row] - 1 : end;

  /// Bytes the grammar does not cover; empty for codes whose body is fully decoded.
  Uint8List get undecoded => Uint8List.sublistView(bytes, _types.bodyEnd[_row], _labelStart);

  Uint8List get descriptorBytes => Uint8List.sublistView(bytes, offset, end);

  int get _value => _types.value[_row];

  int get _wordCount => _types.wordsCount[_row];

  int _wordAt(int index) => _run._tables.typeWord.value[_types.wordsFirst[_row] + index];

  int get _textCount => _types.textsCount[_row];

  String _text(int at, int length) => String.fromCharCodes(bytes, at, at + length);

  String _textAt(int index) {
    final texts = _run._tables.typeText, row = _types.textsFirst[_row] + index;
    return _text(texts.textAt[row], texts.textLen[row]);
  }

  int? get _property => _types.present[_row] & TypeField.property.bit != 0 ? _value : null;

  /// A descriptor of [code] over [body]: the length word, [flags] with the label bit set when
  /// [label] is given, the code, the body, then the Pascal label padded to an even length.
  static Uint8List descriptor(int code, List<int> body, {String? label, int flags = 0}) {
    final labelBytes = label == null ? const <int>[] : [label.length, ...label.codeUnits, if (label.length.isEven) 0];
    final out = Uint8List(_descriptorHead + body.length + labelBytes.length);
    ByteData.sublistView(out).setUint16(VctpDescriptor.length.offset, out.length);
    out[VctpDescriptor.flags.offset] = flags | (label == null ? 0 : ViTypeFlag.label.mask);
    out[VctpDescriptor.typeCode.offset] = code;
    out.setAll(_descriptorHead, body);
    out.setAll(_descriptorHead + body.length, labelBytes);
    return out;
  }

  static List<int> _u16(int value) => [(value >> 8) & 0xff, value & 0xff];

  static List<int> _u32(int value) => [..._u16(value >> 16), ..._u16(value)];
}

/// `0x00`: no body.
final class ViVoidType extends ViType {
  ViVoidType._(super.run, super.row) : super._();

  static Uint8List encode({String? label, int flags = 0}) =>
      ViType.descriptor(TypeCode.voidType, const [], label: label, flags: flags);
}

/// `0x01`–`0x0e`: a numeric scalar with one property byte, absent in the inline grammar.
final class ViNumericType extends ViType {
  ViNumericType._(super.run, super.row) : super._();

  /// The body byte; role TODO. Null in the inline grammar.
  int? get property => _property;

  /// A numeric of [code], `TypeCode.i8` to `TypeCode.complexExt`.
  static Uint8List encode(int code, {String? label, int property = 0, int flags = 0}) =>
      ViType.descriptor(code, [property], label: label, flags: flags);

  /// Bytes of one flattened value: `1` for the 8-bit integers up to `32` for an extended
  /// complex.
  int get width => switch (code) {
    TypeCode.i8 || TypeCode.u8 => 1,
    TypeCode.i16 || TypeCode.u16 => 2,
    TypeCode.i32 || TypeCode.u32 || TypeCode.sgl => 4,
    TypeCode.i64 || TypeCode.u64 || TypeCode.dbl || TypeCode.complexSgl => 8,
    TypeCode.ext || TypeCode.complexDbl => 16,
    _ => 32,
  };
}

/// `0x15`–`0x17`: an enumeration: a count of Pascal items padded to an even length, then one
/// property byte, absent in the inline grammar.
final class ViEnumType extends ViType {
  ViEnumType._(super.run, super.row) : super._();

  int get itemCount => _textCount;

  String itemAt(int index) => _textAt(index);

  List<String> get items => [for (var i = 0; i < itemCount; i++) itemAt(i)];

  /// The byte after the items; role TODO. Null in the inline grammar.
  int? get property => _property;

  /// An enumeration of [code], `TypeCode.enumU8` to `TypeCode.enumU32`, over [items] in ring
  /// order.
  static Uint8List encode(int code, List<String> items, {String? label, int property = 0, int flags = 0}) {
    final body = [
      ...ViType._u16(items.length),
      for (final item in items) ...[item.length, ...item.codeUnits],
    ];
    return ViType.descriptor(code, [...body, if (body.length.isOdd) 0, property], label: label, flags: flags);
  }

  /// Bytes of one flattened value: the item index as a `u8`, `u16` or `u32`.
  int get width => switch (code) {
    TypeCode.enumU8 => 1,
    TypeCode.enumU16 => 2,
    _ => 4,
  };
}

/// `0x19`–`0x1e`: a numeric with units; body not decoded.
final class ViUnitType extends ViType {
  ViUnitType._(super.run, super.row) : super._();

  /// Bytes of one flattened value, as for the numeric the units qualify.
  int get width => switch (code) {
    TypeCode.unitSgl => 4,
    TypeCode.unitDbl || TypeCode.unitComplexSgl => 8,
    TypeCode.unitExt || TypeCode.unitComplexDbl => 16,
    _ => 32,
  };
}

/// `0x20`, `0x21`: no body.
final class ViBooleanType extends ViType {
  ViBooleanType._(super.run, super.row) : super._();

  /// Bytes of one flattened value: one, or two for the `0x20` form.
  int get width => code == TypeCode.booleanU16 ? 2 : 1;

  static Uint8List encode({int code = TypeCode.boolean, String? label, int flags = 0}) =>
      ViType.descriptor(code, const [], label: label, flags: flags);
}

/// `0x30` string, `0x32` path, `0x33` picture, `0x3f` substring: a maximum length word;
/// `0x34` C string: no body.
final class ViStringType extends ViType {
  ViStringType._(super.run, super.row) : super._();

  /// `0xFFFFFFFF` when unbounded; null for a C string.
  int? get maxLength => code == TypeCode.cString ? null : _value;

  /// A string of [code], `TypeCode.string` unless given, [maxLength] long at most; a C string
  /// has no length word.
  static Uint8List encode({
    int code = TypeCode.string,
    int maxLength = kViUnboundedLength,
    String? label,
    int flags = 0,
  }) =>
      ViType.descriptor(code, code == TypeCode.cString ? const [] : ViType._u32(maxLength), label: label, flags: flags);
}

/// `0x37`: a tag: a maximum length word and a tag kind, then a body not decoded.
final class ViTagType extends ViType {
  ViTagType._(super.run, super.row) : super._();

  int get tagKind => _value;
}

/// `0x40` array, `0x41` array data pointer, `0x4f` subarray: a dimension count, one size word
/// per dimension (`0xFFFFFFFF` when variable) and the element's pool index.
final class ViArrayType extends ViType {
  ViArrayType._(super.run, super.row) : super._();

  int get dimCount => _wordCount;

  int dimSizeAt(int dim) => _wordAt(dim);

  int get elementIndex => _value;

  /// An array of the descriptor at [element], one dimension per entry of [dimSizes]; [code]
  /// is `TypeCode.array` unless given.
  static Uint8List encode(
    int element, {
    List<int> dimSizes = const [kViUnboundedLength],
    int code = TypeCode.array,
    String? label,
    int flags = 0,
  }) => ViType.descriptor(
    code,
    [...ViType._u16(dimSizes.length), for (final size in dimSizes) ...ViType._u32(size), ...ViType._u16(element)],
    label: label,
    flags: flags,
  );
}

/// `0x50`: a cluster: a member count and one pool index per member.
final class ViClusterType extends ViType {
  ViClusterType._(super.run, super.row) : super._();

  int get memberCount => _wordCount;

  int memberIndexAt(int index) => _wordAt(index);

  List<int> get memberIndices => [for (var i = 0; i < memberCount; i++) memberIndexAt(i)];

  static Uint8List encode(List<int> members, {String? label, int flags = 0}) => ViType.descriptor(
    TypeCode.cluster,
    [...ViType._u16(members.length), for (final member in members) ...ViType._u16(member)],
    label: label,
    flags: flags,
  );
}

/// `0x53`: no body.
final class ViVariantType extends ViType {
  ViVariantType._(super.run, super.row) : super._();

  static Uint8List encode({String? label, int flags = 0}) =>
      ViType.descriptor(TypeCode.variant, const [], label: label, flags: flags);
}

/// `0x54`: measurement data with a flavor word.
final class ViMeasureDataType extends ViType {
  ViMeasureDataType._(super.run, super.row) : super._();

  int get flavorCode => _value;

  /// Null for a code [ViMeasureDataFlavor] does not name.
  ViMeasureDataFlavor? get flavor => ViMeasureDataFlavor.ofCode(flavorCode);
}

/// The measurement shape a `0x54` type carries, by its flavor word.
enum ViMeasureDataFlavor {
  /// A waveform of `f64` samples in the layout of LabVIEW 6.
  oldFloat64Waveform(1, 8),
  int16Waveform(2, 2),
  float64Waveform(3, 8),
  float32Waveform(5, 4),

  /// A 16-byte timestamp.
  timeStamp(6, null),

  /// A digital table: `u32` transitions and a `u8` matrix.
  digitalData(7, null),

  /// A timestamp, a `f64` interval, a digital table, an error cluster and an attribute variant.
  digitalWaveform(8, null),

  /// An array of `f64` waveforms.
  dynamicData(9, null),
  floatExtWaveform(10, 16),
  uint8Waveform(11, 1),
  uint16Waveform(12, 2),
  uint32Waveform(13, 4),
  int8Waveform(14, 1),
  int32Waveform(15, 4),
  complex64Waveform(16, 8),
  complex128Waveform(17, 16),
  complexExtWaveform(18, 32),
  int64Waveform(19, 8),
  uint64Waveform(20, 8);

  const ViMeasureDataFlavor(this.code, this.sampleWidth);

  final int code;

  /// Bytes of one sample for a waveform flavor: a timestamp, a `f64` interval, an array of
  /// samples, an error cluster and an attribute variant; null for the other shapes.
  final int? sampleWidth;

  static final Map<int, ViMeasureDataFlavor> _byCode = {for (final flavor in values) flavor.code: flavor};

  static ViMeasureDataFlavor? ofCode(int code) => _byCode[code];
}

/// `0x70`: a reference with a kind word, then a body its kind selects: for the kinds
/// [ViRefnumKind.hasClients] marks, a client count and one pool index per client. The rest
/// is not decoded.
final class ViRefnumType extends ViType {
  ViRefnumType._(super.run, super.row) : super._();

  int get refKind => _value;

  /// Types the reference is parameterised by: one, the record cluster, for a datalog; none
  /// for a kind whose body is not a client list.
  int get clientCount => _wordCount;

  int clientIndexAt(int index) => _wordAt(index);

  /// Null for a code [ViRefnumKind] does not name.
  ViRefnumKind? get refnumKind => ViRefnumKind.fromCode(refKind);

  /// For a [ViRefnumKind.classInstance], the class's library-qualified name, outermost first:
  /// after the client words, a byte counting the rest, then the components as Pascal strings
  /// padded to an even length (`Option Parser.lvlib`, `Option.lvclass`); the root class is the
  /// bare text `LabVIEW Object`. Empty for any other kind.
  late final List<String> classQualifiedName = List.unmodifiable([for (var i = 0; i < _textCount; i++) _textAt(i)]);
}

/// `0x80` pointer: no body; `0x83` pointer to a pool index.
final class ViPointerType extends ViType {
  ViPointerType._(super.run, super.row) : super._();

  /// Null for `0x80`.
  int? get targetIndex => code == TypeCode.ptrTo ? _value : null;
}

/// `0xf0`: a function: a parameter count and one pool index per parameter, then a body not
/// decoded.
final class ViFunctionType extends ViType {
  ViFunctionType._(super.run, super.row) : super._();

  int get parameterCount => _wordCount;

  int parameterIndexAt(int index) => _wordAt(index);

  /// A function over the descriptors at [parameters], a connector pane's type; [trailer] is
  /// the bytes after the parameter list, which are not decoded.
  static Uint8List encode(List<int> parameters, {List<int> trailer = const [], int flags = 0}) =>
      ViType.descriptor(TypeCode.function, [
        ...ViType._u16(parameters.length),
        for (final parameter in parameters) ...ViType._u16(parameter),
        ...trailer,
      ], flags: flags);
}

/// `0xf1`: a typedef: an id word, a count of Pascal path components, then the base
/// descriptor inline to the end; its length word is not its extent.
final class ViTypedefType extends ViType {
  ViTypedefType._(super.run, super.row) : super._();

  int get id => _value;

  int get componentCount => _textCount;

  String componentAt(int index) => _textAt(index);

  ViType get base => _run._typeAt(_types.base[_row]);

  /// The base's label: a typedef carries no label of its own.
  @override
  String? get label => base.label;
}

/// `0xf2`: a polymorphic VI reference with an id word.
final class ViPolyViType extends ViType {
  ViPolyViType._(super.run, super.row) : super._();

  int get id => _value;
}

/// A type code with no decoded body: fixed point, blocks and codes not named by [TypeCode].
final class ViUnknownType extends ViType {
  ViUnknownType._(super.run, super.row) : super._();
}

final class ViTypePool extends ByteRecord {
  /// [legacy] selects the inline descriptor grammar of the pools LabVIEW 8.5 and older embed
  /// in other blocks.
  ViTypePool(Uint8List bytes, {bool legacy = false})
    : this._(bytes, ViTypeRun._loose(bytes, legacy ? TypeFrame.inlinePool : TypeFrame.pool));

  ViTypePool._(Uint8List bytes, this._run) : super(bytes, layout);

  factory ViTypePool.ofSection(ViSection section) {
    final tables = section.doc.tables, pools = tables.typePool;
    for (var pool = 0; pool < pools.length; pool++) {
      if (pools.section[pool] == section.row && pools.frame[pool] == TypeFrame.pool.index) {
        final bytes = section.bytes;
        return ViTypePool._(bytes, ViTypeRun._(section.doc, pool, bytes));
      }
    }
    return ViTypePool(section.bytes);
  }

  final ViTypeRun _run;

  /// One view per descriptor, in pool order.
  List<ViType> get types => _run.types;

  int get length => types.length;

  ViType operator [](int index) => types[index];

  /// Number of top-level types, after the descriptors.
  int get topLevelCount => _run._topLevelCount;

  /// Where the top-level list starts: the end of the last descriptor, where a new one goes.
  int get descriptorsEnd => _run.end;

  /// The pool index of the top-level type at [index].
  int topLevelIndexAt(int index) => _run._topLevelIndexAt(index);

  List<int> get topLevelIndices => [for (var i = 0; i < topLevelCount; i++) topLevelIndexAt(i)];

  static const count = U32(0); // Number of descriptors.
  static const _descriptors = Entries(4, VctpDescriptor.layout, count: count);
  static const _topLevelCount = U16(4);
  static const _topLevelIndices = U16List(6, count: _topLevelCount); // Descriptor index of each top-level type.

  static const layout = ByteLayout([count, _descriptors, _topLevelCount, _topLevelIndices]);
}

/// Whether [bytes] decode as a type pool, in the inline grammar when [legacy].
bool typePoolFrames(Uint8List bytes, {bool legacy = false}) {
  final doc = ViDoc.ofTypes(bytes, legacy ? TypeFrame.inlinePool : TypeFrame.pool);
  try {
    return doc.tables.typePool.fault[0] == TypeFault.none.index;
  } finally {
    doc.dispose();
  }
}

int? serializedDefaultSize(ViType t, List<ViType> pool, [int depth = 0]) {
  if (depth > 64) return null;
  switch (t) {
    case ViVoidType():
      return 0;
    case ViNumericType():
      return t.width;
    case ViBooleanType():
      return t.width;
    case ViEnumType():
      return t.width;
    case ViRefnumType():
      return 4;
    case ViClusterType():
      if (t.memberCount == 0) return null;
      var total = 0;
      for (var i = 0; i < t.memberCount; i++) {
        final m = t.memberIndexAt(i);
        if (m >= pool.length) return null;
        final s = serializedDefaultSize(pool[m], pool, depth + 1);
        if (s == null) return null;
        total += s;
      }
      return total;
    case ViTypedefType():
      return serializedDefaultSize(t.base, pool, depth + 1);
    default:
      return null;
  }
}

const int kDataSpaceInitTableBytes = 51 * 4;

List<ViType> clusterFields(ViType c, List<ViType> types) => switch (c) {
  ViClusterType() => [
    for (var i = 0; i < c.memberCount; i++)
      if (c.memberIndexAt(i) < types.length) types[c.memberIndexAt(i)],
  ],
  _ => const [],
};

/// [clusterFields] with each member's typedef unwound to the type it defines.
List<ViType> clusterBaseFields(ViType c, List<ViType> types) => [
  for (final member in clusterFields(c, types)) typedefBase(member),
];

/// [type] with any typedef wrapping unwound to the type it defines.
ViType typedefBase(ViType type) {
  var base = type;
  while (base is ViTypedefType) {
    base = base.base;
  }
  return base;
}

String typeLabel(ViType t, List<ViType> types) {
  if (t case ViArrayType(:final elementIndex) when elementIndex < types.length) {
    return 'array<${types[elementIndex].kind.name}>';
  }
  return t.kind.name;
}

List<ViType> namedTypes(List<ViType> types) => [
  for (final type in types)
    if (type.label != null) type,
];

Map<String, int> typeKindHistogram(List<ViType> types) {
  final counts = <ViDataType, int>{};
  for (final type in types) {
    counts.update(type.kind, (n) => n + 1, ifAbsent: () => 1);
  }
  final entries = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  return {for (final entry in entries) entry.key.name: entry.value};
}

/// Whether [members] have the shape of an error cluster: a boolean, an i32 and a string.
bool isErrorClusterShape(List<ViType> members) =>
    members.length == 3 &&
    members[0].kind == ViDataType.boolean &&
    members[1].kind == ViDataType.i32 &&
    members[2].kind == ViDataType.string;
