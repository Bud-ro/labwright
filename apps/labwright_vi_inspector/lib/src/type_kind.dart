import 'dart:ui' show Color;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwCarriesBasis, LwTypeCodes;

import 'diagram_scene.dart';

const Color _grey = Color(0xFF8A8A8A);

enum TypeKind {
  numericFloat(Color(0xFFFF6600), Color(0xFFE8732A)),
  numericInt(Color(0xFF0000FF), Color(0xFF1F6FE0)),
  enumRing(Color(0xFF0000FF), Color(0xFF1FA0C0), LwTypeCodes.enumU8),
  string(Color(0xFFFF00FF), Color(0xFFDD00DD), LwTypeCodes.string),
  boolean(Color(0xFF006600), Color(0xFF2A8A2A), LwTypeCodes.boolean),
  cluster(_grey, Color(0xFF8A6B3A), LwTypeCodes.cluster),
  array(_grey, Color(0xFF4A6BB0)),
  refnum(_grey, Color(0xFF3A8A8A)),
  path(Color(0xFF006666), Color(0xFF3FA64B), LwTypeCodes.path),
  function(Color(0xFFE8C547), Color(0xFFE8C547)),
  unknown(_grey, Color(0xFF707070));

  const TypeKind(this.tint, this.swatch, [this.artCode]);

  final Color tint;

  final Color swatch;

  final int? artCode;

  bool get known => this != unknown;

  static TypeKind ofCode(int code) => switch (code) {
    LwTypeCodes.i8 ||
    LwTypeCodes.i16 ||
    LwTypeCodes.i32 ||
    LwTypeCodes.i64 ||
    LwTypeCodes.u8 ||
    LwTypeCodes.u16 ||
    LwTypeCodes.u32 ||
    LwTypeCodes.u64 => numericInt,
    LwTypeCodes.sgl ||
    LwTypeCodes.dbl ||
    LwTypeCodes.ext ||
    LwTypeCodes.complexSgl ||
    LwTypeCodes.complexDbl ||
    LwTypeCodes.complexExt => numericFloat,
    LwTypeCodes.enumU8 ||
    LwTypeCodes.enumU16 ||
    LwTypeCodes.enumU32 => enumRing,
    LwTypeCodes.boolean => boolean,
    LwTypeCodes.string ||
    LwTypeCodes.cString ||
    LwTypeCodes.pascalString ||
    LwTypeCodes.subString => string,
    LwTypeCodes.path => path,
    LwTypeCodes.cluster => cluster,
    LwTypeCodes.array ||
    LwTypeCodes.subArray ||
    LwTypeCodes.arrayDataPointer => array,
    LwTypeCodes.refnum => refnum,
    _ => unknown,
  };

  static TypeKind of(SceneObject object) {
    if (object.carriesBasis == LwCarriesBasis.unknown) return unknown;
    if (object.carries == LwTypeCodes.function &&
        object.carriesBasis == LwCarriesBasis.evidence) {
      return function;
    }
    return ofCode(object.carries);
  }
}
