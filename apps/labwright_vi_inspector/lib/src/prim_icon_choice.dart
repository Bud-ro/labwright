import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwDiagramClass, LwNodeKind, LwObjectFlags, LwPrimitive, lwNone;

import 'diagram_scene.dart';
import 'prim_icon_keys.dart';

export 'prim_icon_keys.dart';

const Set<LwDiagramClass> _singleOpClasses = {
  LwDiagramClass.buildArray,
  LwDiagramClass.bundle,
  LwDiagramClass.concatenateStrings,
  LwDiagramClass.indexArray,
  LwDiagramClass.compoundArithmetic,
  LwDiagramClass.formatIntoString,
  LwDiagramClass.mergeErrors,
  LwDiagramClass.replaceArraySubset,
};

const int _compoundOpShift = 16;
const int _byteMask = 0xff;
const int _compoundRowsBase = 0x100;
const int _buildArrayRowsLead = 1;
const int _buildArrayRowsLimit = 36;

enum PrimFallbackGlyph {
  add(LwPrimitive.add, '+'),
  subtract(LwPrimitive.subtract, '−'),
  multiply(LwPrimitive.multiply, '×'),
  divide(LwPrimitive.divide, '÷'),
  increment(LwPrimitive.increment, '+1'),
  decrement(LwPrimitive.decrement, '−1'),
  squareRoot(LwPrimitive.squareRoot, 'sqrt'),
  and(LwPrimitive.and, '&'),
  or(LwPrimitive.or, 'or'),
  exclusiveOr(LwPrimitive.exclusiveOr, 'xor'),
  not(LwPrimitive.not, '!'),
  equal(LwPrimitive.equal, '='),
  notEqual(LwPrimitive.notEqual, '≠'),
  greater(LwPrimitive.greater, '>'),
  less(LwPrimitive.less, '<'),
  equalToZero(LwPrimitive.equalTo0, '=0'),
  notEqualToZero(LwPrimitive.notEqualTo0, '≠0'),
  greaterThanZero(LwPrimitive.greaterThan0, '>0'),
  lessThanZero(LwPrimitive.lessThan0, '<0'),
  greaterOrEqualToZero(LwPrimitive.greaterOrEqualTo0, '≥0'),
  lessOrEqualToZero(LwPrimitive.lessOrEqualTo0, '≤0'),
  select(LwPrimitive.select, 'sel'),
  toByteInteger(LwPrimitive.toByteInteger, 'I8'),
  toWordInteger(LwPrimitive.toWordInteger, 'I16'),
  toLongInteger(LwPrimitive.toLongInteger, 'I32'),
  toUnsignedByteInteger(LwPrimitive.toUnsignedByteInteger, 'U8'),
  toUnsignedWordInteger(LwPrimitive.toUnsignedWordInteger, 'U16'),
  toUnsignedLongInteger(LwPrimitive.toUnsignedLongInteger, 'U32'),
  toSinglePrecisionFloat(LwPrimitive.toSinglePrecisionFloat, 'SGL'),
  toDoublePrecisionFloat(LwPrimitive.toDoublePrecisionFloat, 'DBL'),
  typeCast(LwPrimitive.typeCast, 'cast'),
  logicalShift(LwPrimitive.logicalShift, 'shl'),
  rotateLeftWithCarry(LwPrimitive.rotateLeftWithCarry, 'rlc'),
  rotateRightWithCarry(LwPrimitive.rotateRightWithCarry, 'rrc'),
  arraySize(LwPrimitive.arraySize, 'siz'),
  buildPath(LwPrimitive.buildPath, 'pth'),
  stringLength(LwPrimitive.stringLength, 'len');

  const PrimFallbackGlyph(this.primitive, this.glyph);

  final LwPrimitive primitive;
  final String glyph;

  static String? of(int primResId) {
    final primitive = LwPrimitive.of(primResId);
    for (final g in values) {
      if (g.primitive == primitive) return g.glyph;
    }
    return null;
  }
}

int? sceneIconKey(SceneObject o) =>
    scenePrimResId(o) ??
    (_singleOpClasses.contains(o.diagramClass) ? -o.classCode : null);

int? scenePrimResId(SceneObject o) {
  final node = o.node;
  if (node == null || node.kind != LwNodeKind.primitive) return null;
  return node.what == lwNone ? null : node.what;
}

int? sceneIconBaseKey(SceneObject o) {
  final id = scenePrimResId(o);
  if (id != null) {
    final variant = o.node!.variant;
    final primitive = LwPrimitive.of(id);
    for (final option in PrimIconOption.values) {
      if (option.primitive == primitive && variant != 0) {
        return primIconOptionKeyOf(id, option);
      }
    }
    return id;
  }
  return _singleOpClasses.contains(o.diagramClass) ? -o.classCode : null;
}

int sceneClassVariantKey(DiagramScene scene, SceneObject node) {
  final holders = [
    for (final c in scene.childrenOf(node))
      if (c.diagramClass == LwDiagramClass.terminalHolder) c,
  ];
  var rows = 0;
  if (node.diagramClass == LwDiagramClass.compoundArithmetic) {
    rows =
        _compoundRowsBase | ((node.objFlags >> _compoundOpShift) & _byteMask);
  } else if (node.diagramClass == LwDiagramClass.buildArray &&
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
