import 'dart:ui' show Color;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwTypeFamily, LwTypeCode, lwCatalog;

import 'diagram_scene.dart';

const Color _gray = Color(0xFF8A8A8A);

final Map<int, LwTypeFamily> _families = {
  for (final row in lwCatalog.typeCodes) row.code.value: row.family,
};

LwTypeFamily typeFamily(int code) => _families[code] ?? LwTypeFamily.other;

enum TypeKind {
  numericFloat(Color(0xFFFF7F00), Color(0xFFE8732A)),
  numericInt(Color(0xFF0000FF), Color(0xFF1F6FE0)),
  enumRing(Color(0xFF0000FF), Color(0xFF1FA0C0), LwTypeCode.enumU8),
  string(Color(0xFFFF00FF), Color(0xFFDD00DD), LwTypeCode.string),
  boolean(Color(0xFF007F00), Color(0xFF2A8A2A), LwTypeCode.boolean),
  cluster(_gray, Color(0xFF8A6B3A), LwTypeCode.cluster),
  array(_gray, Color(0xFF4A6BB0)),
  refnum(_gray, Color(0xFF3A8A8A)),
  path(Color(0xFF007F7F), Color(0xFF3FA64B), LwTypeCode.path),
  function(Color(0xFFE8C547), Color(0xFFE8C547)),
  unknown(_gray, Color(0xFF707070));

  const TypeKind(this.tint, this.swatch, [this.artCode]);

  final Color tint;

  final Color swatch;

  final LwTypeCode? artCode;

  bool get known => this != unknown;

  static TypeKind ofCode(int code) => switch (typeFamily(code)) {
    LwTypeFamily.integer => numericInt,
    LwTypeFamily.float || LwTypeFamily.complex => numericFloat,
    LwTypeFamily.enumeration => enumRing,
    LwTypeFamily.boolean => boolean,
    LwTypeFamily.string => string,
    LwTypeFamily.path => path,
    LwTypeFamily.cluster => cluster,
    LwTypeFamily.array => array,
    LwTypeFamily.refnum => refnum,
    _ => unknown,
  };

  static TypeKind of(SceneObject object) => ofCode(object.carries);
}
