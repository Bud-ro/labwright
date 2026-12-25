import 'dart:ui' show Color;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwCarriesBasis, LwTypeCode, LwTypeCodeFamily;

import 'diagram_scene.dart';

const Color _gray = Color(0xFF8A8A8A);
const int _codeCount = 256;

final List<LwTypeCodeFamily> _families = () {
  final out = List.filled(_codeCount, LwTypeCodeFamily.other);
  for (final t in LwTypeCode.values) {
    out[t.value] = t.family;
  }
  return out;
}();

LwTypeCodeFamily typeFamily(int code) =>
    code >= 0 && code < _codeCount ? _families[code] : LwTypeCodeFamily.other;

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
    LwTypeCodeFamily.integer => numericInt,
    LwTypeCodeFamily.float || LwTypeCodeFamily.complex => numericFloat,
    LwTypeCodeFamily.enum$ => enumRing,
    LwTypeCodeFamily.boolean => boolean,
    LwTypeCodeFamily.string => string,
    LwTypeCodeFamily.path => path,
    LwTypeCodeFamily.cluster => cluster,
    LwTypeCodeFamily.array => array,
    LwTypeCodeFamily.refnum => refnum,
    LwTypeCodeFamily.other ||
    LwTypeCodeFamily.void$ ||
    LwTypeCodeFamily.fixedPoint ||
    LwTypeCodeFamily.picture ||
    LwTypeCodeFamily.timestamp ||
    LwTypeCodeFamily.variant ||
    LwTypeCodeFamily.waveform ||
    LwTypeCodeFamily.class$ ||
    LwTypeCodeFamily.function ||
    LwTypeCodeFamily.typedef ||
    LwTypeCodeFamily.tag => unknown,
  };

  static TypeKind of(SceneObject object) {
    if (object.carriesBasis == LwCarriesBasis.unknown) return unknown;
    if (typeFamily(object.carries) == LwTypeCodeFamily.function &&
        object.carriesBasis == LwCarriesBasis.evidence) {
      return function;
    }
    return ofCode(object.carries);
  }
}
