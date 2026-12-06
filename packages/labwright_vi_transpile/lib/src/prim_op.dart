import 'package:labwright_rsrc/labwright_rsrc.dart';

extension type const PrimOp(int id) {
  static const add = PrimOp(LwPrimitives.add);
  static const addArrayElements = PrimOp(LwPrimitives.addArrayElements);
  static const and = PrimOp(LwPrimitives.and);
  static const arraySize = PrimOp(LwPrimitives.arraySize);
  static const buildPath = PrimOp(LwPrimitives.buildPath);
  static const byteArrayToString = PrimOp(LwPrimitives.byteArrayToString);
  static const decrement = PrimOp(LwPrimitives.decrement);
  static const divide = PrimOp(LwPrimitives.divide);
  static const emptyArray = PrimOp(LwPrimitives.emptyArray);
  static const emptyStringPath = PrimOp(LwPrimitives.emptyStringPath);
  static const equal = PrimOp(LwPrimitives.equal);
  static const equalToZero = PrimOp(LwPrimitives.equalTo0);
  static const exclusiveOr = PrimOp(LwPrimitives.exclusiveOr);
  static const greater = PrimOp(LwPrimitives.greater);
  static const greaterOrEqualToZero = PrimOp(LwPrimitives.greaterOrEqualTo0);
  static const greaterThanZero = PrimOp(LwPrimitives.greaterThan0);
  static const increment = PrimOp(LwPrimitives.increment);
  static const less = PrimOp(LwPrimitives.less);
  static const lessOrEqualToZero = PrimOp(LwPrimitives.lessOrEqualTo0);
  static const lessThanZero = PrimOp(LwPrimitives.lessThan0);
  static const logicalShift = PrimOp(LwPrimitives.logicalShift);
  static const matchPattern = PrimOp(LwPrimitives.matchPattern);
  static const multiply = PrimOp(LwPrimitives.multiply);
  static const not = PrimOp(LwPrimitives.not);
  static const notANumberPathRefnum = PrimOp(LwPrimitives.notANumberPathRefnum);
  static const notEqual = PrimOp(LwPrimitives.notEqual);
  static const notEqualToZero = PrimOp(LwPrimitives.notEqualTo0);
  static const numberToHexadecimalString = PrimOp(LwPrimitives.numberToHexadecimalString);
  static const or = PrimOp(LwPrimitives.or);
  static const quotientRemainder = PrimOp(LwPrimitives.quotientRemainder);
  static const randomNumber = PrimOp(LwPrimitives.randomNumber01);
  static const reverse1dArray = PrimOp(LwPrimitives.reverse1DArray);
  static const rotateLeftWithCarry = PrimOp(LwPrimitives.rotateLeftWithCarry);
  static const rotateRightWithCarry = PrimOp(LwPrimitives.rotateRightWithCarry);
  static const search1dArray = PrimOp(LwPrimitives.search1DArray);
  static const select = PrimOp(LwPrimitives.select);
  static const stringLength = PrimOp(LwPrimitives.stringLength);
  static const stringSubset = PrimOp(LwPrimitives.stringSubset);
  static const stringToByteArray = PrimOp(LwPrimitives.stringToByteArray);
  static const subtract = PrimOp(LwPrimitives.subtract);
  static const swapBytes = PrimOp(LwPrimitives.swapBytes);
  static const swapWords = PrimOp(LwPrimitives.swapWords);
  static const toByteInteger = PrimOp(LwPrimitives.toByteInteger);
  static const toDoublePrecisionFloat = PrimOp(LwPrimitives.toDoublePrecisionFloat);
  static const toLongInteger = PrimOp(LwPrimitives.toLongInteger);
  static const toLowerCase = PrimOp(LwPrimitives.toLowerCase);
  static const toQuadInteger = PrimOp(LwPrimitives.toQuadInteger);
  static const toSinglePrecisionFloat = PrimOp(LwPrimitives.toSinglePrecisionFloat);
  static const toUnsignedByteInteger = PrimOp(LwPrimitives.toUnsignedByteInteger);
  static const toUnsignedLongInteger = PrimOp(LwPrimitives.toUnsignedLongInteger);
  static const toUnsignedQuadInteger = PrimOp(LwPrimitives.toUnsignedQuadInteger);
  static const toUnsignedWordInteger = PrimOp(LwPrimitives.toUnsignedWordInteger);
  static const toWordInteger = PrimOp(LwPrimitives.toWordInteger);
  static const typeCast = PrimOp(LwPrimitives.typeCast);
  static const waitMs = PrimOp(LwPrimitives.waitMs);

  static PrimOp? fromId(int id) => _names.containsKey(id) ? PrimOp(id) : null;

  static List<PrimOp> get values => [for (final id in _names.keys) PrimOp(id)];

  String get opName => _names[id] ?? '';

  String get basis => _bases[id] ?? '';
}

final Map<int, String> _names = {
  for (var i = 0; i < LwCatalogue.primitives.length; i++)
    if (LwCatalogue.primitives.name(i).isNotEmpty) LwCatalogue.primitives.id(i): LwCatalogue.primitives.name(i),
};

final Map<int, String> _bases = {
  for (var i = 0; i < LwCatalogue.primitives.length; i++)
    if (LwCatalogue.primitives.name(i).isNotEmpty) LwCatalogue.primitives.id(i): LwCatalogue.primitives.basis(i),
};
