import 'dart:ui' show Color;

import 'package:labwright_rsrc/next.dart' show LwTypeCode;

import 'diagram_scene.dart';

const Color _gray = Color(0xFF8A8A8A);

enum TypeFamily {
  other,
  void$,
  integer,
  float,
  complex,
  fixedPoint,
  enum$,
  boolean,
  string,
  path,
  picture,
  array,
  cluster,
  variant,
  refnum,
  function,
  typedef,
  tag,
}

TypeFamily typeFamily(int code) => switch (LwTypeCode(code)) {
  LwTypeCode.void$ => TypeFamily.void$,
  LwTypeCode.i8 ||
  LwTypeCode.i16 ||
  LwTypeCode.i32 ||
  LwTypeCode.i64 ||
  LwTypeCode.u8 ||
  LwTypeCode.u16 ||
  LwTypeCode.u32 ||
  LwTypeCode.u64 => TypeFamily.integer,
  LwTypeCode.sgl ||
  LwTypeCode.dbl ||
  LwTypeCode.ext ||
  LwTypeCode.unitSgl ||
  LwTypeCode.unitDbl ||
  LwTypeCode.unitExt => TypeFamily.float,
  LwTypeCode.complexSgl ||
  LwTypeCode.complexDbl ||
  LwTypeCode.complexExt ||
  LwTypeCode.unitComplexSgl ||
  LwTypeCode.unitComplexDbl ||
  LwTypeCode.unitComplexExt => TypeFamily.complex,
  LwTypeCode.fixedPoint => TypeFamily.fixedPoint,
  LwTypeCode.enumU8 ||
  LwTypeCode.enumU16 ||
  LwTypeCode.enumU32 => TypeFamily.enum$,
  LwTypeCode.booleanU16 || LwTypeCode.boolean => TypeFamily.boolean,
  LwTypeCode.string ||
  LwTypeCode.cString ||
  LwTypeCode.pascalString ||
  LwTypeCode.subString => TypeFamily.string,
  LwTypeCode.path => TypeFamily.path,
  LwTypeCode.picture => TypeFamily.picture,
  LwTypeCode.array ||
  LwTypeCode.arrayDataPointer ||
  LwTypeCode.subArray => TypeFamily.array,
  LwTypeCode.cluster => TypeFamily.cluster,
  LwTypeCode.variant => TypeFamily.variant,
  LwTypeCode.refnum || LwTypeCode.typedRefnum => TypeFamily.refnum,
  LwTypeCode.function => TypeFamily.function,
  LwTypeCode.typedef => TypeFamily.typedef,
  LwTypeCode.tag => TypeFamily.tag,
  _ => TypeFamily.other,
};

enum TypeKind {
  numericFloat(Color(0xFFFF6600), Color(0xFFE8732A)),
  numericInt(Color(0xFF0000FF), Color(0xFF1F6FE0)),
  enumRing(Color(0xFF0000FF), Color(0xFF1FA0C0), LwTypeCode.enumU8),
  string(Color(0xFFFF00FF), Color(0xFFDD00DD), LwTypeCode.string),
  boolean(Color(0xFF006600), Color(0xFF2A8A2A), LwTypeCode.boolean),
  cluster(_gray, Color(0xFF8A6B3A), LwTypeCode.cluster),
  array(_gray, Color(0xFF4A6BB0)),
  refnum(_gray, Color(0xFF3A8A8A)),
  path(Color(0xFF006666), Color(0xFF3FA64B), LwTypeCode.path),
  function(Color(0xFFE8C547), Color(0xFFE8C547)),
  unknown(_gray, Color(0xFF707070));

  const TypeKind(this.tint, this.swatch, [this.artCode]);

  final Color tint;

  final Color swatch;

  final LwTypeCode? artCode;

  bool get known => this != unknown;

  static TypeKind ofCode(int code) => switch (typeFamily(code)) {
    TypeFamily.integer => numericInt,
    TypeFamily.float || TypeFamily.complex => numericFloat,
    TypeFamily.enum$ => enumRing,
    TypeFamily.boolean => boolean,
    TypeFamily.string => string,
    TypeFamily.path => path,
    TypeFamily.cluster => cluster,
    TypeFamily.array => array,
    TypeFamily.refnum => refnum,
    _ => unknown,
  };

  static TypeKind of(SceneObject object) => ofCode(object.carries);
}
