import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwDiagramClasses, LwNodeKind, LwObjectFlags, lwNone;

import 'diagram_scene.dart';

const Set<int> _singleOpClasses = {
  LwDiagramClasses.buildArray,
  LwDiagramClasses.bundle,
  LwDiagramClasses.concatenateStrings,
  LwDiagramClasses.indexArray,
  LwDiagramClasses.compoundArithmetic,
  LwDiagramClasses.formatIntoString,
  LwDiagramClasses.mergeErrors,
  LwDiagramClasses.replaceArraySubset,
};

const int _compoundOpShift = 16;
const int _byteMask = 0xff;
const int _compoundRowsBase = 0x100;
const int _buildArrayRowsLead = 1;
const int _buildArrayRowsLimit = 36;
const int _optionKeyBase = -0x1800000000000000;
const int _optionShift = 8;
const int _variantTerminalMask = 0xff;
const int _variantClassShift = 8;
const int _variantKeyBase = -0x100000;
const int _variantRowsKeyBase = -0x2000000;
const int _variantRowsShift = 36;

enum PrimIconOption {
  lines(8070),
  legacyData(1166);

  const PrimIconOption(this.primResId);

  final int primResId;
}

int primIconOptionKeyOf(int primResId, PrimIconOption option) =>
    _optionKeyBase - ((primResId << _optionShift) | option.index);

int classVariantKeyOf(int classCode, int terminals, {int rows = 0}) {
  final packed =
      (classCode << _variantClassShift) | (terminals & _variantTerminalMask);
  return rows == 0
      ? _variantKeyBase - packed
      : _variantRowsKeyBase - ((packed << _variantRowsShift) | rows);
}

enum PrimFallbackGlyph {
  add(1050, '+'),
  subtract(1051, '−'),
  multiply(1052, '×'),
  divide(1053, '÷'),
  increment(1057, '+1'),
  decrement(1058, '−1'),
  squareRoot(1060, 'sqrt'),
  and(1061, '&'),
  or(1062, 'or'),
  exclusiveOr(1063, 'xor'),
  not(1064, '!'),
  equal(1102, '='),
  notEqual(1105, '≠'),
  greater(1110, '>'),
  less(1111, '<'),
  equalToZero(1113, '=0'),
  notEqualToZero(1116, '≠0'),
  greaterThanZero(1117, '>0'),
  lessThanZero(1118, '<0'),
  greaterOrEqualToZero(1114, '≥0'),
  lessOrEqualToZero(1115, '≤0'),
  select(1516, 'sel'),
  toByteInteger(1140, 'I8'),
  toWordInteger(1141, 'I16'),
  toLongInteger(1142, 'I32'),
  toUnsignedByteInteger(1143, 'U8'),
  toUnsignedWordInteger(1144, 'U16'),
  toUnsignedLongInteger(1145, 'U32'),
  toSinglePrecisionFloat(1146, 'SGL'),
  toDoublePrecisionFloat(1147, 'DBL'),
  typeCast(1166, 'cast'),
  logicalShift(1081, 'shl'),
  rotateLeftWithCarry(1606, 'rlc'),
  rotateRightWithCarry(1607, 'rrc'),
  arraySize(1809, 'siz'),
  buildPath(1419, 'pth'),
  stringLength(1502, 'len');

  const PrimFallbackGlyph(this.primResId, this.glyph);

  final int primResId;
  final String glyph;

  static String? of(int primResId) {
    for (final g in values) {
      if (g.primResId == primResId) return g.glyph;
    }
    return null;
  }
}

int? scenePrimResId(SceneObject o) {
  final node = o.node;
  if (node == null || node.kind != LwNodeKind.primitive) return null;
  return node.what == lwNone ? null : node.what;
}

int? sceneIconBaseKey(SceneObject o) {
  final id = scenePrimResId(o);
  if (id != null) {
    final variant = o.node!.variant;
    for (final option in PrimIconOption.values) {
      if (option.primResId == id && variant != 0) {
        return primIconOptionKeyOf(id, option);
      }
    }
    return id;
  }
  return _singleOpClasses.contains(o.classCode) ? -o.classCode : null;
}

int sceneClassVariantKey(DiagramScene scene, SceneObject node) {
  final holders = [
    for (final c in scene.childrenOf(node))
      if (c.classCode == LwDiagramClasses.terminalHolder) c,
  ];
  var rows = 0;
  if (node.classCode == LwDiagramClasses.compoundArithmetic) {
    rows =
        _compoundRowsBase | ((node.objFlags >> _compoundOpShift) & _byteMask);
  } else if (node.classCode == LwDiagramClasses.buildArray &&
      holders.length >= 2 &&
      holders.length <= _buildArrayRowsLimit) {
    rows = _buildArrayRowsLead;
    for (final holder in holders.skip(1)) {
      final concatenates = scene
          .childrenOf(holder)
          .any((t) => LwObjectFlags(t.objFlags).has(LwObjectFlags.concatenate));
      rows = (rows << 1) | (concatenates ? 1 : 0);
    }
  }
  return classVariantKeyOf(node.classCode, holders.length, rows: rows);
}
