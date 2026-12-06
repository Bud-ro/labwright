/// `VCTP` - VI Type Pool: [ViTypePool]
///
/// Every data type as a descriptor, then the list of top-level types that the heaps, `TM80`,
/// `CONP` and `DFDS` refer to by index. A descriptor is a length word, a flag byte, a type
/// code, a body whose shape the code selects, and, when [ViTypeFlag.label] is set, a Pascal
/// label padded to an even length; the same grammar appears inline in `TM80` and `DTHP` and
/// inside typedefs, where it predates the type pool and omits the property byte of numerics
/// and enums. The section stores the payload in the zlib envelope that [inflateHeapPayload]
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
import '../decode.dart' show inflateHeapPayload;
import '../viparse.dart';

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

/// The data type a descriptor's type code names.
enum ViDataType {
  voidType,
  i8,
  i16,
  i32,
  i64,
  u8,
  u16,
  u32,
  u64,
  sgl,
  dbl,
  ext,
  complexSgl,
  complexDbl,
  complexExt,
  enumU8,
  enumU16,
  enumU32,
  boolean,
  string,
  cString,
  pascalString,
  subString,
  path,
  picture,
  tag,
  array,
  arrayDataPointer,
  subArray,
  cluster,
  variant,
  measureData,
  complexFixedPoint,
  fixedPoint,
  refnum,
  block,
  typeBlock,
  voidBlock,
  alignedBlock,
  repeatedBlock,
  alignmentMarker,
  ptr,
  ptrTo,
  function,
  typeDef,
  polyVi,
  unknown;

  /// Whether the type is an integer, float, complex or enum scalar.
  bool get isNumeric => switch (this) {
    i8 || i16 || i32 || i64 || u8 || u16 || u32 || u64 => true,
    sgl || dbl || ext || complexSgl || complexDbl || complexExt => true,
    enumU8 || enumU16 || enumU32 => true,
    _ => false,
  };
}

/// The type codes at descriptor offset 3.
abstract final class TypeCode {
  static const int voidType = 0x00;
  static const int i8 = 0x01;
  static const int i16 = 0x02;
  static const int i32 = 0x03;
  static const int i64 = 0x04;
  static const int u8 = 0x05;
  static const int u16 = 0x06;
  static const int u32 = 0x07;
  static const int u64 = 0x08;
  static const int sgl = 0x09;
  static const int dbl = 0x0a;
  static const int ext = 0x0b;
  static const int complexSgl = 0x0c;
  static const int complexDbl = 0x0d;
  static const int complexExt = 0x0e;
  static const int enumU8 = 0x15;
  static const int enumU16 = 0x16;
  static const int enumU32 = 0x17;
  static const int unitSgl = 0x19;
  static const int unitDbl = 0x1a;
  static const int unitExt = 0x1b;
  static const int unitComplexSgl = 0x1c;
  static const int unitComplexDbl = 0x1d;
  static const int unitComplexExt = 0x1e;
  static const int booleanU16 = 0x20;
  static const int boolean = 0x21;
  static const int string = 0x30;
  static const int path = 0x32;
  static const int picture = 0x33;
  static const int cString = 0x34;
  static const int pascalString = 0x35;
  static const int tag = 0x37;
  static const int subString = 0x3f;
  static const int array = 0x40;
  static const int arrayDataPointer = 0x41;
  static const int subArray = 0x4f;
  static const int cluster = 0x50;
  static const int variant = 0x53;
  static const int measureData = 0x54;
  static const int complexFixedPoint = 0x5e;
  static const int fixedPoint = 0x5f;
  static const int block = 0x60;
  static const int typeBlock = 0x61;
  static const int voidBlock = 0x62;
  static const int alignedBlock = 0x63;
  static const int repeatedBlock = 0x64;
  static const int alignmentMarker = 0x65;
  static const int refnum = 0x70;
  static const int ptr = 0x80;
  static const int ptrTo = 0x83;
  static const int function = 0xf0;
  static const int typeDef = 0xf1;
  static const int polyVi = 0xf2;
}

const Map<int, ViDataType> _typeCodes = {
  TypeCode.voidType: ViDataType.voidType,
  TypeCode.i8: ViDataType.i8,
  TypeCode.i16: ViDataType.i16,
  TypeCode.i32: ViDataType.i32,
  TypeCode.i64: ViDataType.i64,
  TypeCode.u8: ViDataType.u8,
  TypeCode.u16: ViDataType.u16,
  TypeCode.u32: ViDataType.u32,
  TypeCode.u64: ViDataType.u64,
  TypeCode.sgl: ViDataType.sgl,
  TypeCode.dbl: ViDataType.dbl,
  TypeCode.ext: ViDataType.ext,
  TypeCode.complexSgl: ViDataType.complexSgl,
  TypeCode.complexDbl: ViDataType.complexDbl,
  TypeCode.complexExt: ViDataType.complexExt,
  TypeCode.enumU8: ViDataType.enumU8,
  TypeCode.enumU16: ViDataType.enumU16,
  TypeCode.enumU32: ViDataType.enumU32,
  TypeCode.boolean: ViDataType.boolean,
  TypeCode.string: ViDataType.string,
  TypeCode.path: ViDataType.path,
  TypeCode.picture: ViDataType.picture,
  TypeCode.cString: ViDataType.cString,
  TypeCode.pascalString: ViDataType.pascalString,
  TypeCode.tag: ViDataType.tag,
  TypeCode.subString: ViDataType.subString,
  TypeCode.array: ViDataType.array,
  TypeCode.arrayDataPointer: ViDataType.arrayDataPointer,
  TypeCode.subArray: ViDataType.subArray,
  TypeCode.cluster: ViDataType.cluster,
  TypeCode.variant: ViDataType.variant,
  TypeCode.measureData: ViDataType.measureData,
  TypeCode.complexFixedPoint: ViDataType.complexFixedPoint,
  TypeCode.fixedPoint: ViDataType.fixedPoint,
  TypeCode.block: ViDataType.block,
  TypeCode.typeBlock: ViDataType.typeBlock,
  TypeCode.voidBlock: ViDataType.voidBlock,
  TypeCode.alignedBlock: ViDataType.alignedBlock,
  TypeCode.repeatedBlock: ViDataType.repeatedBlock,
  TypeCode.alignmentMarker: ViDataType.alignmentMarker,
  TypeCode.refnum: ViDataType.refnum,
  TypeCode.ptr: ViDataType.ptr,
  TypeCode.ptrTo: ViDataType.ptrTo,
  TypeCode.function: ViDataType.function,
  TypeCode.typeDef: ViDataType.typeDef,
  TypeCode.polyVi: ViDataType.polyVi,
};

ViDataType? dataTypeOfCode(int code) => _typeCodes[code];

const int _descriptorHead = 4;

/// The length word of a string, path or array dimension whose size is not fixed.
const int kViUnboundedLength = 0xffffffff;

/// One type descriptor: a view over [bytes] from [offset] for [length] bytes.
///
/// Subclasses expose the body their type code selects. Bytes between the decoded body and
/// the label, or to the end for codes whose body is not decoded, are [undecoded].
sealed class ViType {
  ViType._(this.bytes, this.offset, this.length, int bodyEnd, {bool exact = true})
    : _bodyEnd = bodyEnd,
      _labelStart = _findLabel(bytes, offset, length, bodyEnd, exact),
      kind = _typeCodes[bytes[offset + VctpDescriptor.typeCode.offset]] ?? ViDataType.unknown {
    label = hasLabel ? String.fromCharCodes(bytes, _labelStart + 1, _labelStart + 1 + bytes[_labelStart]) : null;
  }

  final Uint8List bytes;

  final int offset;

  /// The descriptor's extent; for a typedef's inline base this is the remaining bytes, not
  /// the base's own length word.
  final int length;

  final int _bodyEnd;

  final int _labelStart;

  int get end => offset + length;

  /// The length word at offset 0, which for a typedef's inline base differs from [length].
  int get declaredLength => ByteData.sublistView(bytes).getUint16(offset + VctpDescriptor.length.offset);

  int get flags => bytes[offset + VctpDescriptor.flags.offset];

  int get code => bytes[offset + VctpDescriptor.typeCode.offset];

  final ViDataType kind;

  bool get hasLabel => flags & ViTypeFlag.label.mask != 0;

  late final String? label;

  /// Bytes the grammar does not cover; empty for codes whose body is fully decoded.
  Uint8List get undecoded => Uint8List.sublistView(bytes, _bodyEnd, _labelStart);

  Uint8List get descriptorBytes => Uint8List.sublistView(bytes, offset, end);

  static bool _labelEndsAt(Uint8List bytes, int at, int end) {
    final n = bytes[at];
    return at + 1 + n + ((1 + n) & 1) == end && (n.isOdd || bytes[end - 1] == 0);
  }

  static int _findLabel(Uint8List bytes, int offset, int length, int bodyEnd, bool exact) {
    final end = offset + length;
    assert(bodyEnd <= end, 'the body lies inside the descriptor');
    if (bytes[offset + VctpDescriptor.flags.offset] & ViTypeFlag.label.mask == 0) {
      assert(!exact || bodyEnd == end, 'an unlabelled descriptor ends with its body');
      return end;
    }
    if (exact) {
      assert(bodyEnd < end && _labelEndsAt(bytes, bodyEnd, end), 'the label follows the body and ends the descriptor');
      return bodyEnd;
    }
    for (var at = end - 1; at >= bodyEnd; at--) {
      if (_labelEndsAt(bytes, at, end)) return at;
    }
    assert(false, 'a labelled descriptor ends with its Pascal label');
    return end;
  }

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

  /// The descriptor at [offset] whose extent is [length]; [legacy] selects the inline grammar
  /// of `TM80` and `DTHP`, without the property byte after numerics and enum items.
  static ViType at(Uint8List bytes, int offset, int length, {bool legacy = false}) {
    assert(length >= _descriptorHead && offset + length <= bytes.length, 'a descriptor has its head inside the bytes');
    final view = ByteData.sublistView(bytes);
    final body = offset + _descriptorHead;
    switch (bytes[offset + VctpDescriptor.typeCode.offset]) {
      case TypeCode.voidType:
        return ViVoidType._(bytes, offset, length, body);
      case >= TypeCode.i8 && <= TypeCode.complexExt:
        return ViNumericType._(bytes, offset, length, legacy ? body : body + 1);
      case >= TypeCode.enumU8 && <= TypeCode.enumU32:
        return ViEnumType._(bytes, offset, length, view, hasProperty: !legacy);
      case >= TypeCode.unitSgl && <= TypeCode.unitComplexExt:
        return ViUnitType._(bytes, offset, length, body);
      case TypeCode.booleanU16 || TypeCode.boolean:
        return ViBooleanType._(bytes, offset, length, body);
      case TypeCode.string || TypeCode.path || TypeCode.picture || TypeCode.subString:
        return ViStringType._(bytes, offset, length, body + 4);
      case TypeCode.cString:
        return ViStringType._(bytes, offset, length, body);
      case TypeCode.tag:
        return ViTagType._(bytes, offset, length, body + 6);
      case TypeCode.array || TypeCode.arrayDataPointer || TypeCode.subArray:
        return ViArrayType._(bytes, offset, length, body + 4 + 4 * view.getUint16(body));
      case TypeCode.cluster:
        return ViClusterType._(bytes, offset, length, body + 2 + 2 * view.getUint16(body));
      case TypeCode.variant:
        return ViVariantType._(bytes, offset, length, body);
      case TypeCode.measureData:
        return ViMeasureDataType._(bytes, offset, length, body + 2);
      case TypeCode.refnum:
        return ViRefnumType._(bytes, offset, length, body + 2);
      case TypeCode.ptr:
        return ViPointerType._(bytes, offset, length, body);
      case TypeCode.ptrTo:
        return ViPointerType._(bytes, offset, length, body + 2);
      case TypeCode.function:
        return ViFunctionType._(bytes, offset, length, body + 2 + 2 * view.getUint16(body));
      case TypeCode.typeDef:
        return ViTypedefType._(bytes, offset, length, legacy: legacy);
      case TypeCode.polyVi:
        return ViPolyViType._(bytes, offset, length, body + 4);
      default:
        return ViUnknownType._(bytes, offset, length, body);
    }
  }
}

/// `0x00`: no body.
final class ViVoidType extends ViType {
  ViVoidType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  static Uint8List encode({String? label, int flags = 0}) =>
      ViType.descriptor(TypeCode.voidType, const [], label: label, flags: flags);
}

/// `0x01`–`0x0e`: a numeric scalar with one property byte, absent in the inline grammar.
final class ViNumericType extends ViType {
  ViNumericType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  /// The body byte; role TODO. Null in the inline grammar.
  int? get property => _bodyEnd > offset + _descriptorHead ? bytes[offset + _descriptorHead] : null;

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
  ViEnumType._(Uint8List bytes, int offset, int length, ByteData view, {required bool hasProperty})
    : _itemOffsets = _items(bytes, offset, length, view),
      _hasProperty = hasProperty,
      super._(bytes, offset, length, _itemsEnd(bytes, offset, length, view) + (hasProperty ? 1 : 0));

  final List<int> _itemOffsets;

  final bool _hasProperty;

  int get itemCount => _itemOffsets.length;

  String itemAt(int index) {
    final at = _itemOffsets[index];
    return String.fromCharCodes(bytes, at + 1, at + 1 + bytes[at]);
  }

  List<String> get items => [for (var i = 0; i < itemCount; i++) itemAt(i)];

  /// The byte after the items; role TODO. Null in the inline grammar.
  int? get property => _hasProperty ? bytes[_bodyEnd - 1] : null;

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

  static List<int> _items(Uint8List bytes, int offset, int length, ByteData view) {
    final body = offset + _descriptorHead;
    final count = view.getUint16(body);
    assert(count <= length, 'the item count fits the descriptor');
    final offsets = List<int>.filled(count, 0);
    var at = body + 2;
    for (var i = 0; i < count; i++) {
      assert(at < offset + length, 'item $i has a length byte');
      offsets[i] = at;
      at += 1 + bytes[at];
    }
    return offsets;
  }

  static int _itemsEnd(Uint8List bytes, int offset, int length, ByteData view) {
    final body = offset + _descriptorHead;
    var at = body + 2;
    for (var i = view.getUint16(body); i > 0; i--) {
      at += 1 + bytes[at];
    }
    return at + ((at - body) & 1);
  }
}

/// `0x19`–`0x1e`: a numeric with units; body not decoded.
final class ViUnitType extends ViType {
  ViUnitType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._(exact: false);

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
  ViBooleanType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  /// Bytes of one flattened value: one, or two for the `0x20` form.
  int get width => code == TypeCode.booleanU16 ? 2 : 1;

  static Uint8List encode({int code = TypeCode.boolean, String? label, int flags = 0}) =>
      ViType.descriptor(code, const [], label: label, flags: flags);
}

/// `0x30` string, `0x32` path, `0x33` picture, `0x3f` substring: a maximum length word;
/// `0x34` C string: no body.
final class ViStringType extends ViType {
  ViStringType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  /// `0xFFFFFFFF` when unbounded; null for a C string.
  int? get maxLength =>
      code == TypeCode.cString ? null : ByteData.sublistView(bytes).getUint32(offset + _descriptorHead);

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
  ViTagType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._(exact: false);

  int get tagKind => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead + 4);
}

/// `0x40` array, `0x41` array data pointer, `0x4f` subarray: a dimension count, one size word
/// per dimension (`0xFFFFFFFF` when variable) and the element's pool index.
final class ViArrayType extends ViType {
  ViArrayType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  int get dimCount => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead);

  int dimSizeAt(int dim) => ByteData.sublistView(bytes).getUint32(offset + _descriptorHead + 2 + 4 * dim);

  int get elementIndex => ByteData.sublistView(bytes).getUint16(_bodyEnd - 2);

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
  ViClusterType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  int get memberCount => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead);

  int memberIndexAt(int index) => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead + 2 + 2 * index);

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
  ViVariantType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  static Uint8List encode({String? label, int flags = 0}) =>
      ViType.descriptor(TypeCode.variant, const [], label: label, flags: flags);
}

/// `0x54`: measurement data with a flavor word.
final class ViMeasureDataType extends ViType {
  ViMeasureDataType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  int get flavorCode => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead);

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

/// `0x70`: a reference with a kind word and, for a kind whose [ViRefnumKind.hasClientList] is
/// set, a client count and one pool index per client. TODO: the bytes after the kind word of
/// the other kinds, and the bytes after a client list, are not decoded.
final class ViRefnumType extends ViType {
  ViRefnumType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._(exact: false);

  int get refKind => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead);

  /// Types the reference is parameterised by: one, the record cluster, for a datalog. Null for
  /// a kind that carries no client list, and where the descriptor has no room for the count.
  int? get clientCount {
    if (!(refnumKind?.hasClientList ?? false)) return null;
    final at = offset + _descriptorHead + _clientCountAfterHead;
    return at + 2 <= _labelStart ? ByteData.sublistView(bytes).getUint16(at) : null;
  }

  int clientIndexAt(int index) =>
      ByteData.sublistView(bytes).getUint16(offset + _descriptorHead + _clientsAfterHead + 2 * index);

  static const int _clientCountAfterHead = 2;

  static const int _clientsAfterHead = 4;

  /// Null for a code [ViRefnumKind] does not name.
  ViRefnumKind? get refnumKind => ViRefnumKind.ofCode(refKind);

  int? get controlClassCode {
    if (refnumKind != ViRefnumKind.lvObjectControl) return null;
    final at = offset + _descriptorHead + 4 + 2 * clientCount;
    if (at + 2 > end) return null;
    return ByteData.sublistView(bytes).getUint16(at);
  }

  ViControlRefClass? get controlRefClass => ViControlRefClass.ofCode(controlClassCode);

  /// For a [ViRefnumKind.classInstance], the class's library-qualified name, outermost first:
  /// after the client words, a byte counting the rest, then the components as Pascal strings
  /// padded to an even length (`Option Parser.lvlib`, `Option.lvclass`); the root class is the
  /// bare text `LabVIEW Object`. Empty for any other kind.
  List<String> get classQualifiedName {
    final clients = clientCount;
    if (refnumKind != ViRefnumKind.classInstance || clients == null) return const [];
    final at = offset + _descriptorHead + _clientsAfterHead + 2 * clients;
    if (at >= end) return const [];
    final count = bytes[at];
    final limit = at + 1 + count;
    if (limit > end) return const [];
    final names = <String>[];
    var pos = at + 1;
    while (pos < limit) {
      final length = bytes[pos];
      if (length == 0) {
        pos++;
        continue;
      }
      if (pos + 1 + length > limit) return [String.fromCharCodes(bytes, at + 1, limit)];
      names.add(String.fromCharCodes(bytes, pos + 1, pos + 1 + length));
      pos += 1 + length;
    }
    return names;
  }
}

/// The class of control a [ViRefnumKind.lvObjectControl] reference is to, by the code after
/// its client indices, with the name LabVIEW shows on a local variable of it.
// TODO(control-ref-class): the rest of the code table is not yet decoded.
enum ViControlRefClass {
  digital(0x12, 'Digital'),
  string(0x1b, 'String'),
  enumeration(0x23, 'Enum');

  const ViControlRefClass(this.code, this.displayName);
  final int code;
  final String displayName;
  static ViControlRefClass? ofCode(int? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// What a `0x70` refnum refers to, by its kind word. A flattened refnum is a `u32` except
/// where a member says otherwise.
enum ViRefnumKind {
  generic(0),
  dataLog(1, hasClientList: true),
  byteStream(2),
  device(3),
  occurrence(4),
  tcpConnection(5),
  autoRef(7),
  lvObjectControl(8, hasClientList: true),
  menu(9),

  /// Flattened as `[u32 length][name]`.
  imaq(11),
  dataSocket(13),

  /// Flattened as `[u32 length][resource name]`.
  visa(14),

  /// Flattened as `[u32 length][resource name]`.
  ivi(15),
  udpConnection(16),
  notifier(17, hasClientList: true),
  queue(18, hasClientList: true),
  irdaConnection(19),
  userDefined(20),

  /// Flattened as `[u32 length][tag]`.
  userDefinedTag(21),
  eventRegistration(23),
  dotNet(24),
  userEvent(25, hasClientList: true),
  callback(27),

  /// Flattened as `[u32 length][tag]`, then two more length-prefixed strings, a `u32` and a
  /// fourth length-prefixed string.
  userDefinedTagFlattened(29),

  /// Flattened as `[u32 levels]`, then a Pascal library name padded to four bytes, four `u16`
  /// version words per level and, unless the single level is version zero, one
  /// `[u32 length][bytes]` per level.
  classInstance(30, hasClientList: true),
  bluetoothConnection(31),
  dataValueReference(32, hasClientList: true),
  fifo(33, hasClientList: true),
  tdmsFile(34);

  const ViRefnumKind(this.code, {this.hasClientList = false});

  final int code;

  final bool hasClientList;

  static final Map<int, ViRefnumKind> _byCode = {for (final kind in values) kind.code: kind};

  static ViRefnumKind? ofCode(int code) => _byCode[code];
}

/// `0x80` pointer: no body; `0x83` pointer to a pool index.
final class ViPointerType extends ViType {
  ViPointerType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  /// Null for `0x80`.
  int? get targetIndex =>
      code == TypeCode.ptrTo ? ByteData.sublistView(bytes).getUint16(offset + _descriptorHead) : null;
}

/// `0xf0`: a function: a parameter count and one pool index per parameter, then a body not
/// decoded.
final class ViFunctionType extends ViType {
  ViFunctionType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._(exact: false);

  int get parameterCount => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead);

  int parameterIndexAt(int index) => ByteData.sublistView(bytes).getUint16(offset + _descriptorHead + 2 + 2 * index);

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
  ViTypedefType._(Uint8List bytes, int offset, int length, {required bool legacy})
    : _componentOffsets = _components(bytes, offset, length),
      _legacy = legacy,
      super._(bytes, offset, length, offset + length);

  final List<int> _componentOffsets;

  final bool _legacy;

  int get id => ByteData.sublistView(bytes).getUint32(offset + _descriptorHead);

  int get componentCount => _componentOffsets.length;

  String componentAt(int index) {
    final at = _componentOffsets[index];
    return String.fromCharCodes(bytes, at + 1, at + 1 + bytes[at]);
  }

  int get _baseOffset => _componentOffsets.isEmpty
      ? offset + _descriptorHead + 8
      : _componentOffsets.last + 1 + bytes[_componentOffsets.last];

  ViType get base => ViType.at(bytes, _baseOffset, end - _baseOffset, legacy: _legacy);

  /// The base's label: a typedef carries no label of its own.
  @override
  String? get label => hasLabel ? super.label : base.label;

  static List<int> _components(Uint8List bytes, int offset, int length) {
    final view = ByteData.sublistView(bytes);
    assert(length >= _descriptorHead + 8, 'a typedef has its id and component count');
    final count = view.getUint32(offset + _descriptorHead + 4);
    if (count > length) throw ViFormatException('a typedef claims $count components in $length bytes');
    final offsets = List<int>.filled(count, 0);
    var at = offset + _descriptorHead + 8;
    for (var i = 0; i < count; i++) {
      assert(at < offset + length, 'component $i has a length byte');
      offsets[i] = at;
      at += 1 + bytes[at];
    }
    assert(at + _descriptorHead <= offset + length, 'the inline base follows the components');
    return offsets;
  }
}

/// `0xf2`: a polymorphic VI reference with an id word.
final class ViPolyViType extends ViType {
  ViPolyViType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._();

  int get id => ByteData.sublistView(bytes).getUint32(offset + _descriptorHead);
}

/// A type code with no decoded body: fixed point, blocks and codes not named by [TypeCode].
final class ViUnknownType extends ViType {
  ViUnknownType._(super.bytes, super.offset, super.length, super.bodyEnd) : super._(exact: false);
}

/// The offsets of [count] consecutive descriptors starting at [start], each sized by its
/// length word.
List<int> descriptorOffsets(Uint8List bytes, int start, int count) {
  final view = ByteData.sublistView(bytes);
  if (count > (bytes.length - start) ~/ _descriptorHead) {
    throw ViFormatException('a type pool claims $count descriptors in ${bytes.length - start} bytes');
  }
  final offsets = List<int>.filled(count, 0);
  var at = start;
  for (var i = 0; i < count; i++) {
    assert(at + _descriptorHead <= bytes.length, 'descriptor $i has its head');
    final length = view.getUint16(at + VctpDescriptor.length.offset);
    assert(length >= _descriptorHead && at + length <= bytes.length, 'descriptor $i lies inside the bytes');
    offsets[i] = at;
    at += length;
  }
  return offsets;
}

final class ViTypePool extends ByteRecord {
  /// [legacy] selects the inline descriptor grammar of the pools LabVIEW 8.5 and older embed
  /// in other blocks.
  ViTypePool(Uint8List bytes, {bool legacy = false}) : super(bytes, layout) {
    assert(view.lengthInBytes >= count.end + 2, 'a type pool holds its count and the top-level count');
    final pool = Uint8List.sublistView(view);
    final offsets = descriptorOffsets(pool, _descriptors.offset, count.read(view));
    types = [
      for (final at in offsets) ViType.at(pool, at, view.getUint16(at + VctpDescriptor.length.offset), legacy: legacy),
    ];
    _topLevelOffset = offsets.isEmpty ? _descriptors.offset : types.last.end;
    assert(_topLevelOffset + 2 <= view.lengthInBytes, 'the top-level count follows the descriptors');
    assert(_topLevelOffset + 2 + 2 * topLevelCount == view.lengthInBytes, 'the top-level indices tile the payload');
  }

  /// One view per descriptor, in pool order.
  late final List<ViType> types;

  int get length => types.length;

  ViType operator [](int index) => types[index];

  /// Number of top-level types, after the descriptors.
  int get topLevelCount => view.getUint16(_topLevelOffset);

  /// Where the top-level list starts: the end of the last descriptor, where a new one goes.
  int get descriptorsEnd => _topLevelOffset;

  /// The pool index of the top-level type at [index].
  int topLevelIndexAt(int index) => view.getUint16(_topLevelOffset + 2 + 2 * index);

  List<int> get topLevelIndices => [for (var i = 0; i < topLevelCount; i++) topLevelIndexAt(i)];

  late final int _topLevelOffset;

  static const count = U32(0); // Number of descriptors.
  static const _descriptors = Entries(4, VctpDescriptor.layout, count: count);
  static const _topLevelCount = U16(4);
  static const _topLevelIndices = U16List(6, count: _topLevelCount); // Descriptor index of each top-level type.

  static const layout = ByteLayout([count, _descriptors, _topLevelCount, _topLevelIndices]);
}

/// Whether [bytes] frame as a type pool: the count, each descriptor's length word and the
/// top-level list tile the payload. [ViTypePool] additionally requires every descriptor
/// body and label to be well formed.
bool typePoolFrames(Uint8List bytes) {
  if (bytes.length < ViTypePool.count.end + 2) return false;
  final view = ByteData.sublistView(bytes);
  var at = ViTypePool._descriptors.offset;
  for (var i = ViTypePool.count.read(view); i > 0; i--) {
    if (at + _descriptorHead > bytes.length) return false;
    final length = view.getUint16(at + VctpDescriptor.length.offset);
    if (length < _descriptorHead) return false;
    at += length;
  }
  return at + 2 <= bytes.length && at + 2 + 2 * view.getUint16(at) == bytes.length;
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
