import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'lv_type.dart';

import 'numeric.dart';
import 'type_map.dart';

class LvWireType {
  LvWireType._({required this.dims, required this.element, required this.value});

  /// A scalar wire of [type].
  LvWireType.scalarOf(LvTypeMapping type) : this._(dims: 0, element: type, value: type);

  final LvTypeMapping element;

  final LvTypeMapping value;

  final int dims;

  LvNumericKind? get numeric => element.numeric;

  bool get isMapped => value.isMapped;

  List<LvTypeDecl> get declarations => value.declarations;

  String? get dartType => value.dartType;

  LvCarrier? get carrier => value.carrier;

  String wrap(String expression) => numeric?.wrap(expression) ?? expression;

  String get elementListType => lvArrayDartType(element, 1);

  bool get isErrorCluster => dims == 0 && value.carrier == LvCarrier.error;

  LvWireType get scalar => dims == 0 ? this : LvWireType._(dims: 0, element: element, value: element);
}

/// What a wire's signal word states: the type code of what flows and the array dimensions
/// around it, null when the word leaves them open.
typedef LvSignal = ({int typeCode, int? arrayDims, int depth});

extension LvSignalCode on LvSignal {
  LwTypeCode? get code => LwTypeCode.of(typeCode);
}

LvSignal? lvSignalOf(RsrcDocument doc, int wire) {
  final known = doc.wires.flags(wire);
  if (!known.has(LwWireFlags.hasTypeCode)) return null;
  return (
    typeCode: doc.wires.typeCode(wire),
    arrayDims: known.has(LwWireFlags.hasDimensions) ? doc.wires.dimensions(wire) : null,
    depth: doc.wires.typeDepth(wire),
  );
}

LvWireType mapLvWireType(LvSignal signal) {
  final dims = signal.arrayDims;
  final element = _mapSignalElement(signal.typeCode);
  if (dims == null) {
    final why =
        'wire type code 0x${signal.typeCode.toRadixString(16)} has no pinned '
        'array-depth base, so the wire\'s dimensionality is not decoded';
    return LvWireType._(dims: 0, element: element, value: LvTypeMapping.unmapped(why));
  }
  if (dims == 0 || !element.isMapped) {
    return LvWireType._(dims: dims, element: element, value: element);
  }
  return LvWireType._(dims: dims, element: element, value: LvTypeMapping.array(element, dims));
}

const Set<(LwTypeCode, int)> kLvRefnumContradictedCells = {(LwTypeCode.refnum, 4)};

LvWireType lvRefnumWireType(LvSignal signal, int dims) {
  final element = _mapSignalElement(signal.typeCode);
  if (dims == 0 || !element.isMapped) {
    return LvWireType._(dims: dims, element: element, value: element);
  }
  return LvWireType._(dims: dims, element: element, value: LvTypeMapping.array(element, dims));
}

/// A wire of timestamps at the signal's dimensionality.
LvWireType lvTimestampWireType(LvSignal signal) {
  const element = LvTypeMapping.mapped(LvCarrier.timestamp);
  final dims = signal.arrayDims ?? 0;
  return LvWireType._(dims: dims, element: element, value: dims == 0 ? element : LvTypeMapping.array(element, dims));
}

/// A wire of class objects: [element] at [dims] dimensions.
LvWireType lvClassObjectWireType(LvTypeMapping element, int dims) {
  if (dims == 0 || !element.isMapped) return LvWireType._(dims: dims, element: element, value: element);
  return LvWireType._(dims: dims, element: element, value: LvTypeMapping.array(element, dims));
}

const Map<LwTypeCode, LvCarrier> kLvWireRuntimeCarriers = {
  LwTypeCode.path: LvCarrier.path,
  LwTypeCode.variant: LvCarrier.variant,
  LwTypeCode.refnum: LvCarrier.refnum,
  LwTypeCode.typedRefnum: LvCarrier.refnum,
};

const Set<LwTypeCode> kLvWireRefnumCodes = {LwTypeCode.refnum, LwTypeCode.typedRefnum};

const Set<LwTypeCode> kLvWireClusterCodes = {LwTypeCode.cluster, LwTypeCode.clusterVariant};

LvWireType lvClusterWireType(LvSignal signal, LvType cluster, [LvDeclarations? declarations]) {
  final element = mapLvType(cluster, 0, declarations);
  final dims = signal.arrayDims ?? 0;
  if (dims == 0 || !element.isMapped) {
    return LvWireType._(dims: dims, element: element, value: element);
  }
  return LvWireType._(dims: dims, element: element, value: LvTypeMapping.array(element, dims));
}

LvTypeMapping _mapSignalElement(int rawCode) {
  final code = LwTypeCode.of(rawCode);
  if (LvNumericKind.ofCode(code) case final kind?) {
    return LvTypeMapping.mapped(kind.carrier, numeric: kind);
  }
  if (kLvWireClusterCodes.contains(code)) {
    return LvTypeMapping.unmapped(
      'a cluster wire\'s member types are not in the signal word, and no '
      'endpoint of this wire resolves a cluster descriptor to take them from',
      unmappedCode: rawCode,
    );
  }
  if (code == LwTypeCode.measureData) {
    return LvTypeMapping.unmapped(
      'a measure-data wire\'s flavor is not in the signal word, and no endpoint of this wire '
      'resolves a timestamp descriptor; waveforms have no decided Dart representation',
      unmappedCode: rawCode,
    );
  }
  if (kLvWireRuntimeCarriers[code] case final carrier?) {
    return LvTypeMapping.mapped(carrier, note: carrier == LvCarrier.refnum ? kRefnumSubtypeNote : null);
  }
  switch (code) {
    case LwTypeCode.boolean:
    case LwTypeCode.booleanU16:
      return const LvTypeMapping.mapped(LvCarrier.boolean);
    case LwTypeCode.string:
    case LwTypeCode.cString:
    case LwTypeCode.pascalString:
      return const LvTypeMapping.mapped(LvCarrier.text, note: kStringEncodingNote);
    default:
      return LvTypeMapping.unmapped(
        'wire element type code 0x${rawCode.toRadixString(16)} has no decided Dart '
        'representation',
        unmappedCode: rawCode,
      );
  }
}
