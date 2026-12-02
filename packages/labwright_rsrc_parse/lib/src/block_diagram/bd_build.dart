/// Builds a [BdDiagram] from the block-diagram rows the heap walk filled: [buildBlockDiagram]
/// and [blockDiagramOfHeap] run the passes that depend on the finished tree, and
/// [decodeBdConstValues] runs once the data-space join has resolved each constant's type.
library;

import 'dart:typed_data';

import '../block_tag.dart';
import '../blocks/VCTP_type_pool.dart';
import '../cells/object_summary.dart' show boundsCorrected;
import '../container.dart' show fourCcWord;
import '../doc/native_doc.dart';
import '../generated/doc_tables.dart';
import '../heap/heap_object.dart';
import '../heap/heap_walk.dart';
import 'bd_diagram.dart';
import 'bd_object.dart';

const int _structureAreaCap = 20000;

DocTables looseHeapTables(String tag, Uint8List body, {int sectionIndex = 0}) => parseLooseNative([
  (tag: fourCcWord(tag), index: sectionIndex, secRel: 0, stored: body, bytes: body, compressed: false),
], heaps: true).tables;

/// Builds the object tree of a `BDHb` body (the section payload including its length word),
/// see [blockDiagramOfHeap].
BdDiagram buildBlockDiagram(Uint8List body, {String? version, int sectionIndex = 0}) {
  final tables = looseHeapTables(BlockTag.bdhb.tag, body, sectionIndex: sectionIndex);
  return tables.heap.length == 0
      ? BdDiagram(objects: [], version: version, sectionIndex: sectionIndex)
      : blockDiagramOfHeap(tables, 0, version: version);
}

/// The object tree of the block-diagram heap at [heapRow]. After the walk, label bounds are
/// re-based on their owner, flat-sequence frames are shifted to their declared offsets, items
/// and help text bubble up to the owning control, unknown classes that look like nodes become
/// nodes, unlabelled nodes take their first child label, and controls under a scrolled viewport
/// are re-anchored.
BdDiagram blockDiagramOfHeap(DocTables tables, int heapRow, {String? version}) {
  final diagram = BdDiagram.ofHeap(tables, heapRow, version: version);
  final corrected = boundsCorrected(tables);
  if (!corrected) {
    rebaseLabelBounds(diagram);
    _shiftFlatSequenceFrames(diagram);
  }
  bubbleItemsToControls(diagram);
  bubbleHelpText(diagram);
  _labelNodesFromChildren(diagram, _promoteUnknownNodes(diagram));
  if (!corrected) reanchorScrolledControls(diagram);
  return diagram;
}

void _shiftFlatSequenceFrames(BdDiagram diagram) {
  final sequences = diagram.whereRow(
    (t, row) => t.object.classCode[row] == BdObjectClass.flatSequence.code && t.object.bounds[row] >= 0,
  );
  for (final object in sequences) {
    for (final frame in diagram.childrenOf(object)) {
      final local = frame.bounds;
      final abs = frame.absBounds;
      final owner = object.absBounds;
      if (frame.objectClass != BdObjectClass.sequenceFrame || local == null || abs == null || owner == null) {
        continue;
      }
      shiftSubtree(diagram, frame, dTop: owner.top + local.top - abs.top, dLeft: owner.left + local.left - abs.left);
    }
  }
}

List<int> _promoteUnknownNodes(BdDiagram diagram) {
  final o = diagram.rows!.object, b = diagram.rows!.objectBounds, first = diagram.firstRow;
  final promoted = <int>[];
  for (var row = first; row < first + diagram.objects.length; row++) {
    final at = o.bounds[row];
    if (o.termCount[row] != 0 || at < 0) continue;
    if (BdObjectClass.fromCode(o.classCode[row]).category != BdObjectKind.unknown) continue;
    final width = b.absBoundsRight[at] - b.absBoundsLeft[at], height = b.absBoundsBottom[at] - b.absBoundsTop[at];
    if (width <= 0 || height <= 0 || width * height >= _structureAreaCap) continue;
    final parent = o.parent[row];
    if (parent < first || o.classCode[parent] != BdObjectClass.frame.code) continue;
    var hasStructural = false, hasConnector = false;
    for (final child in diagram.childIndexesOf(row - first)) {
      hasStructural = hasStructural || o.classCode[first + child] == BdObjectClass.terminalHolder.code;
      hasConnector = hasConnector || o.classCode[first + child] == BdObjectClass.connectorTerminal.code;
    }
    if (!hasStructural || hasConnector) continue;
    diagram.objects[row - first].category = BdObjectKind.node;
    promoted.add(row);
  }
  return promoted;
}

void _labelNodesFromChildren(BdDiagram diagram, List<int> promoted) {
  final o = diagram.rows!.object, details = diagram.rows!.objectDetail, first = diagram.firstRow;
  bool hasLabel(int row) => o.detail[row] >= 0 && details.present[o.detail[row]] & ObjectDetailField.label.bit != 0;
  void labelFromChildren(int row) {
    if (hasLabel(row)) return;
    for (final child in diagram.childIndexesOf(row - first)) {
      final childRow = first + child;
      if (o.classCode[childRow] != BdObjectClass.textLabel.code || !hasLabel(childRow)) continue;
      final caption = diagram.objects[child].label?.trim();
      if (caption == null || caption.isEmpty) continue;
      diagram.objects[row - first].label = caption;
      return;
    }
  }

  for (var row = first; row < first + diagram.objects.length; row++) {
    if (o.termCount[row] == 0 && BdObjectClass.fromCode(o.classCode[row]).category == BdObjectKind.node) {
      labelFromChildren(row);
    }
  }
  promoted.forEach(labelFromChildren);
}

const int _intCertainCeil = 0x800000;

const double _dblWindowFloor = 1e-12, _dblWindowCeil = 1e12;

const Set<int> _zeroPayloadLengths = {5, 9};

// TODO: absolute (type 0) and UNC (type 2) path text is not decoded.
/// The segments of a flat relative `PTH0` path joined with backslashes; null for any other
/// path form.
String? decodeFlatPathText(Uint8List? raw) {
  if (raw == null || raw.length < 12) return null;
  if (raw[0] != 0x50 || raw[1] != 0x54 || raw[2] != 0x48 || raw[3] != 0x30) {
    return null;
  }
  final view = ByteData.sublistView(raw);
  final contentLength = view.getUint32(4);
  final end = 8 + contentLength;
  if (end > raw.length) return null;
  final pathType = view.getUint16(8);
  final count = view.getUint16(10);
  if (pathType != 1 || count < 1) return null;
  var offset = 12;
  final segments = <String>[];
  for (var i = 0; i < count; i++) {
    if (offset >= end) return null;
    final len = raw[offset];
    if (offset + 1 + len > end) return null;
    segments.add(String.fromCharCodes(raw, offset + 1, offset + 1 + len));
    offset += 1 + len;
  }
  if (offset != end) return null;
  return segments.join(r'\');
}

/// A constant's value read from its flat bytes by the class of the control that draws it:
/// a path, a four-character string, a boolean, or a small non-negative integer, a zero or a
/// double in a plausible range; null when the bytes do not fit the carrier.
Object? decodeBdConstantValue({
  required BdObjectClass carrier,
  required Uint8List? flat,
  required bool scalar,
  bool hasEnumItems = false,
}) {
  if (flat == null) return null;
  final scalarBytes = scalar ? flat.length : null;
  int? scalarValue;
  if (scalar) {
    var magnitude = 0;
    for (final byte in flat) {
      magnitude = (magnitude << 8) | byte;
    }
    scalarValue = magnitude;
  }
  final raw = scalar ? null : flat;
  switch (carrier) {
    case BdObjectClass.path:
      return decodeFlatPathText(raw);
    case BdObjectClass.string:
      if (raw != null && raw.length == 8) {
        final strLen = ByteData.sublistView(raw).getUint32(0);
        if (strLen == 4 && raw.skip(4).every((b) => b >= 0x20 && b < 0x7f)) {
          return String.fromCharCodes(raw, 4);
        }
      }
      return null;
    case BdObjectClass.boolean:
      if (scalarBytes != null && scalarBytes <= 2 && (scalarValue == 0 || scalarValue == 1)) {
        return scalarValue == 1;
      }
      return null;
    case BdObjectClass.enumRing when hasEnumItems:
    case BdObjectClass.typeDefinition when hasEnumItems:
    case BdObjectClass.numeric:
      if (scalarBytes != null && scalarValue != null) {
        if (scalarValue == 0) return scalarValue;
        final leading = (scalarValue >>> (8 * (scalarBytes - 1))) & 0xff;
        if (leading >= 0x80 || scalarValue >= _intCertainCeil) return null;
        return scalarValue;
      }
      if (carrier != BdObjectClass.numeric || raw == null) return null;
      if (_zeroPayloadLengths.contains(raw.length) && raw.every((byte) => byte == 0)) {
        return 0;
      }
      if (raw.length == 8) {
        final f64Reading = ByteData.sublistView(raw).getFloat64(0);
        if (!f64Reading.isFinite) return null;
        if (f64Reading == 0 || (f64Reading.abs() >= _dblWindowFloor && f64Reading.abs() <= _dblWindowCeil)) {
          return f64Reading;
        }
      }
      return null;
    default:
      return null;
  }
}

int? _flatNumericSize(ViDataType kind) => switch (kind) {
  ViDataType.i8 || ViDataType.u8 || ViDataType.enumU8 => 1,
  ViDataType.i16 || ViDataType.u16 || ViDataType.enumU16 => 2,
  ViDataType.i32 || ViDataType.u32 || ViDataType.enumU32 || ViDataType.sgl => 4,
  ViDataType.i64 || ViDataType.u64 || ViDataType.dbl => 8,
  _ => null,
};

num _flatNumericAt(Uint8List flat, int offset, ViDataType kind, int size) {
  if (kind == ViDataType.sgl) return ByteData.sublistView(flat).getFloat32(offset);
  if (kind == ViDataType.dbl) return ByteData.sublistView(flat).getFloat64(offset);
  var value = 0;
  for (var i = 0; i < size; i++) {
    value = (value << 8) | flat[offset + i];
  }
  final signed = kind == ViDataType.i8 || kind == ViDataType.i16 || kind == ViDataType.i32 || kind == ViDataType.i64;
  return signed ? value.toSigned(8 * size) : value;
}

// TODO: payloads stored wider than their numeric type, and arrays of elements other than numbers
// and strings, are not decoded.
void _typedConstDecode(BdConstant constant, ViResolvedType resolved) {
  final flat = constant.raw;
  final type = resolved.type;
  if (flat == null) return;
  final scalarSize = _flatNumericSize(type.kind);
  if (scalarSize != null) {
    if (flat.isEmpty || flat.length > scalarSize) return;
    if (flat.length < scalarSize && (type.kind == ViDataType.sgl || type.kind == ViDataType.dbl)) {
      return;
    }
    final size = flat.length;
    final kind = size < scalarSize ? ViDataType.u64 : type.kind;
    final value = _flatNumericAt(flat, 0, kind, size);
    if (value is double && !value.isFinite) return;
    constant.numeric = value;
    return;
  }
  if (type.kind == ViDataType.string) {
    if (constant.scalar || flat.length < 4) return;
    final declared = ByteData.sublistView(flat).getUint32(0);
    if (4 + declared == flat.length) {
      constant.text = String.fromCharCodes(flat, 4);
    } else if (declared == 0 && flat.length == 5 && flat[4] == 0) {
      constant.text = '';
    }
    return;
  }
  if (type is! ViArrayType) return;
  final element = resolved.elementType;
  final dimCount = type.dimCount;
  if (element == null || dimCount < 1 || dimCount > 8) return;
  final elementSize = _flatNumericSize(element.kind);
  if ((elementSize == null && element.kind != ViDataType.string) || flat.length < 4 * dimCount) return;
  final view = ByteData.sublistView(flat);
  final dims = [for (var d = 0; d < dimCount; d++) view.getUint32(4 * d)];
  var count = 1;
  for (final dim in dims) {
    count *= dim;
  }
  final emptyPadded = count == 0 && flat.length == 4 * dimCount + 1 && flat.last == 0;
  if (elementSize == null) {
    final texts = <String>[];
    var at = 4 * dimCount;
    for (var i = 0; i < count; i++) {
      if (at + 4 > flat.length) return;
      final length = view.getUint32(at);
      if (at + 4 + length > flat.length) return;
      texts.add(String.fromCharCodes(flat, at + 4, at + 4 + length));
      at += 4 + length;
    }
    if (at != flat.length && !emptyPadded) return;
    constant.arrayDims = dims;
    constant.textArray = texts;
    return;
  }
  final expected = 4 * dimCount + count * elementSize;
  if (flat.length != expected && !emptyPadded) return;
  constant.arrayDims = dims;
  constant.array = [
    for (var i = 0; i < count; i++) _flatNumericAt(flat, 4 * dimCount + i * elementSize, element.kind, elementSize),
  ];
}

/// Fills every constant's [BdConstant] fields: through its resolved type first, then through
/// [decodeBdConstantValue] for the fields still unset.
void decodeBdConstValues(BdDiagram diagram) {
  bool subtreeHasItems(BdObject o, [int depth = 0]) {
    if (o.items.isNotEmpty) return true;
    if (depth >= 16) return false;
    for (final kid in diagram.childrenOf(o)) {
      if (subtreeHasItems(kid, depth + 1)) return true;
    }
    return false;
  }

  for (final object in diagram.whereRow((t, row) => t.object.classCode[row] == BdObjectClass.constant.code)) {
    final constant = object.constant;
    if (constant == null || constant.raw == null) continue;
    if (object.resolvedType case final resolved?) _typedConstDecode(constant, resolved);
    final kids = diagram.childrenOf(object);
    if (kids.isEmpty) continue;
    final carrier = kids.first.objectClass;
    final wantsItems = carrier == BdObjectClass.enumRing || carrier == BdObjectClass.typeDefinition;
    final value = decodeBdConstantValue(
      carrier: carrier,
      flat: constant.raw,
      scalar: constant.scalar,
      hasEnumItems: wantsItems && subtreeHasItems(object),
    );
    if (value is bool) constant.boolValue ??= value;
    if (value is num) constant.numeric ??= value;
    if (value is String) constant.text ??= value;
  }
}
