import 'dart:ui' show Color;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwCarriesBasis, LwCatalogue, LwTypeCode, LwTypeFamily;

import 'diagram_scene.dart';

const Color _grey = Color(0xFF8A8A8A);
const int _codeCount = 256;

final List<LwTypeFamily> _families = () {
  final out = List.filled(_codeCount, LwTypeFamily.other);
  final codes = LwCatalogue.typeCodes;
  for (var i = 0; i < codes.length; i++) {
    out[codes.code(i)] = LwTypeFamily.values[codes.family(i)];
  }
  return out;
}();

LwTypeFamily typeFamily(int code) =>
    code >= 0 && code < _codeCount ? _families[code] : LwTypeFamily.other;

enum TypeKind {
  numericFloat(Color(0xFFFF6600), Color(0xFFE8732A)),
  numericInt(Color(0xFF0000FF), Color(0xFF1F6FE0)),
  enumRing(Color(0xFF0000FF), Color(0xFF1FA0C0), LwTypeCode.enumU8),
  string(Color(0xFFFF00FF), Color(0xFFDD00DD), LwTypeCode.string),
  boolean(Color(0xFF006600), Color(0xFF2A8A2A), LwTypeCode.boolean),
  cluster(_grey, Color(0xFF8A6B3A), LwTypeCode.cluster),
  array(_grey, Color(0xFF4A6BB0)),
  refnum(_grey, Color(0xFF3A8A8A)),
  path(Color(0xFF006666), Color(0xFF3FA64B), LwTypeCode.path),
  function(Color(0xFFE8C547), Color(0xFFE8C547)),
  unknown(_grey, Color(0xFF707070));

  const TypeKind(this.tint, this.swatch, [this.artCode]);

  final Color tint;

  final Color swatch;

  final LwTypeCode? artCode;

  bool get known => this != unknown;

  static TypeKind ofCode(int code) => switch (typeFamily(code)) {
    LwTypeFamily.integer => numericInt,
    LwTypeFamily.float || LwTypeFamily.complex => numericFloat,
    LwTypeFamily.enum$ => enumRing,
    LwTypeFamily.boolean => boolean,
    LwTypeFamily.string => string,
    LwTypeFamily.path => path,
    LwTypeFamily.cluster => cluster,
    LwTypeFamily.array => array,
    LwTypeFamily.refnum => refnum,
    LwTypeFamily.other ||
    LwTypeFamily.void$ ||
    LwTypeFamily.fixedPoint ||
    LwTypeFamily.picture ||
    LwTypeFamily.timestamp ||
    LwTypeFamily.variant ||
    LwTypeFamily.waveform ||
    LwTypeFamily.class$ ||
    LwTypeFamily.function ||
    LwTypeFamily.typedef ||
    LwTypeFamily.tag => unknown,
  };

  static TypeKind of(SceneObject object) {
    if (object.carriesBasis == LwCarriesBasis.unknown) return unknown;
    if (typeFamily(object.carries) == LwTypeFamily.function &&
        object.carriesBasis == LwCarriesBasis.evidence) {
      return function;
    }
    return ofCode(object.carries);
  }
}
