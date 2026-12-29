import 'package:labwright_rsrc/labwright_rsrc.dart' show LwObjectClass;

import 'diagram_scene.dart';
import 'prim_icon_keys.dart';
import 'scene_details.dart';

export 'prim_icon_keys.dart';

const Set<LwObjectClass> _singleOpClasses = {
  LwObjectClass.buildArray,
  LwObjectClass.bundle,
  LwObjectClass.concatenateStrings,
  LwObjectClass.indexArray,
  LwObjectClass.compoundArithmetic,
  LwObjectClass.formatIntoString,
  LwObjectClass.mergeErrors,
  LwObjectClass.replaceArraySubset,
};

const int _compoundOperationBits = 3;
const int _compoundRowsBase = 0x100;
const int _buildArrayRowsLead = 1;
const int _buildArrayRowsLimit = 36;

enum PrimFallbackGlyph {
  add('Add', '+'),
  subtract('Subtract', '−'),
  multiply('Multiply', '×'),
  divide('Divide', '÷'),
  increment('Increment', '+1'),
  decrement('Decrement', '−1'),
  squareRoot('Square Root', 'sqrt'),
  and('And', '&'),
  or('Or', 'or'),
  exclusiveOr('Exclusive Or', 'xor'),
  not('Not', '!'),
  equal('Equal?', '='),
  notEqual('Not Equal?', '≠'),
  greater('Greater?', '>'),
  less('Less?', '<'),
  equalToZero('Equal To 0?', '=0'),
  notEqualToZero('Not Equal To 0?', '≠0'),
  greaterThanZero('Greater Than 0?', '>0'),
  lessThanZero('Less Than 0?', '<0'),
  greaterOrEqualToZero('Greater Or Equal To 0?', '≥0'),
  lessOrEqualToZero('Less Or Equal To 0?', '≤0'),
  select('Select', 'sel'),
  toByteInteger('To Byte Integer', 'I8'),
  toWordInteger('To Word Integer', 'I16'),
  toLongInteger('To Long Integer', 'I32'),
  toUnsignedByteInteger('To Unsigned Byte Integer', 'U8'),
  toUnsignedWordInteger('To Unsigned Word Integer', 'U16'),
  toUnsignedLongInteger('To Unsigned Long Integer', 'U32'),
  toSinglePrecisionFloat('To Single Precision Float', 'SGL'),
  toDoublePrecisionFloat('To Double Precision Float', 'DBL'),
  typeCast('Type Cast', 'cast'),
  logicalShift('Logical Shift', 'shl'),
  rotateLeftWithCarry('Rotate Left With Carry', 'rlc'),
  rotateRightWithCarry('Rotate Right With Carry', 'rrc'),
  arraySize('Array Size', 'siz'),
  buildPath('Build Path', 'pth'),
  stringLength('String Length', 'len');

  const PrimFallbackGlyph(this.primitive, this.glyph);

  final String primitive;
  final String glyph;

  static String? of(int primResId) {
    final primitive = primitiveName(primResId);
    for (final g in values) {
      if (g.primitive == primitive) return g.glyph;
    }
    return null;
  }
}

int? sceneIconKey(SceneObject o) =>
    o.primResId ?? (_singleOpClasses.contains(o.cls) ? -o.classCode : null);

int? scenePrimResId(SceneObject o) => o.primResId;

int? sceneIconBaseKey(SceneObject o) {
  final id = o.primResId;
  final flags = o.model.primitive?.objFlags;
  if (id != null) {
    final name = primitiveName(id);
    for (final option in PrimIconOption.values) {
      if (option.primitive == name && flags != null && option.on(flags)) {
        return primIconOptionKeyOf(id, option);
      }
    }
    return id;
  }
  return _singleOpClasses.contains(o.cls) ? -o.classCode : null;
}

int sceneClassVariantKey(DiagramScene scene, SceneObject node) {
  final holders = [
    for (final c in scene.childrenOf(node))
      if (c.cls == LwObjectClass.terminalHolder) c,
  ];
  var rows = 0;
  if (node.model.compoundArithmetic case final compound?) {
    final flags = compound.objFlags;
    rows =
        _compoundRowsBase |
        flags.operation.value |
        flags.unknown19 << _compoundOperationBits;
  } else if (node.cls == LwObjectClass.buildArray &&
      holders.length >= 2 &&
      holders.length <= _buildArrayRowsLimit) {
    rows = _buildArrayRowsLead;
    for (final holder in holders.skip(1)) {
      final concatenates = scene
          .childrenOf(holder)
          .any(
            (t) => t.model.buildArrayTerminal?.objFlags.concatenate ?? false,
          );
      rows = (rows << 1) | (concatenates ? 1 : 0);
    }
  }
  return classVariantKeyOf(node.classCode, holders.length, rows: rows);
}
