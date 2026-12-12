import 'dart:ui' show Color;

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'diagram_scene.dart';
import 'type_kind.dart';

enum WireStyle {
  solid1px,
  solid2px,
  hollowDouble,
  dotted,
  dottedAlternating,
  zigzag,
  chainLink,
  chainLinkWide,
  braid,
  braidWide,
  braidDense,
  braidDenseWide,
  weave,
}

const int _depthShift = 8;
const int _scalarDepth = 1;
const int _textDepth = 2;
const int _clusterDepth = 3;
const int _wideDepth = 4;

int _cell(int depth, int code) => (depth << _depthShift) | code;

final Map<int, WireStyle> _measured = {
  _cell(1, LwTypeCode.i32.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.i64.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.u8.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.u16.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.u32.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.u64.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.dbl.code): WireStyle.solid1px,
  _cell(1, LwTypeCode.refnum.code): WireStyle.solid1px,
  _cell(2, LwTypeCode.i32.code): WireStyle.solid2px,
  _cell(2, LwTypeCode.u8.code): WireStyle.solid2px,
  _cell(2, LwTypeCode.u32.code): WireStyle.solid2px,
  _cell(2, LwTypeCode.u64.code): WireStyle.solid2px,
  _cell(2, LwTypeCode.refnum.code): WireStyle.solid2px,
  _cell(3, LwTypeCode.i32.code): WireStyle.hollowDouble,
  _cell(1, LwTypeCode.boolean.code): WireStyle.dotted,
  _cell(2, LwTypeCode.boolean.code): WireStyle.dottedAlternating,
  _cell(2, LwTypeCode.string.code): WireStyle.zigzag,
  _cell(2, LwTypeCode.path.code): WireStyle.zigzag,
  _cell(2, LwTypeCode.tag.code): WireStyle.zigzag,
  _cell(3, LwTypeCode.string.code): WireStyle.chainLink,
  _cell(3, LwTypeCode.path.code): WireStyle.chainLink,
  _cell(4, LwTypeCode.string.code): WireStyle.chainLinkWide,
  _cell(3, LwTypeCode.cluster.code): WireStyle.braid,
  _cell(4, LwTypeCode.cluster.code): WireStyle.braidWide,
  _cell(3, LwTypeCode.variant.code): WireStyle.braidDense,
  _cell(4, LwTypeCode.clusterVariant.code): WireStyle.braidDenseWide,
  _cell(3, LwTypeCode.map.code): WireStyle.weave,
};

bool _numeric(int code) => switch (typeFamily(code)) {
  LwTypeFamily.familyInteger ||
  LwTypeFamily.familyFloat ||
  LwTypeFamily.familyComplex => true,
  LwTypeFamily.familyOther ||
  LwTypeFamily.familyVoid ||
  LwTypeFamily.familyFixedPoint ||
  LwTypeFamily.familyEnum ||
  LwTypeFamily.familyBoolean ||
  LwTypeFamily.familyString ||
  LwTypeFamily.familyPath ||
  LwTypeFamily.familyPicture ||
  LwTypeFamily.familyTimestamp ||
  LwTypeFamily.familyArray ||
  LwTypeFamily.familyCluster ||
  LwTypeFamily.familyVariant ||
  LwTypeFamily.familyWaveform ||
  LwTypeFamily.familyRefnum ||
  LwTypeFamily.familyClass ||
  LwTypeFamily.familyFunction ||
  LwTypeFamily.familyTypedef ||
  LwTypeFamily.familyTag => false,
};

bool _boolean(int code) => typeFamily(code) == LwTypeFamily.familyBoolean;

WireStyle? _estimate(int code, int depth) {
  if (_numeric(code)) {
    return switch (depth) {
      _scalarDepth => WireStyle.solid1px,
      _textDepth => WireStyle.solid2px,
      _clusterDepth => WireStyle.hollowDouble,
      _ => null,
    };
  }
  if (_boolean(code)) {
    return switch (depth) {
      _scalarDepth => WireStyle.dotted,
      _textDepth => WireStyle.dottedAlternating,
      _ => null,
    };
  }
  if (switch (typeFamily(code)) {
    LwTypeFamily.familyString ||
    LwTypeFamily.familyPath ||
    LwTypeFamily.familyTag => true,
    LwTypeFamily.familyOther ||
    LwTypeFamily.familyVoid ||
    LwTypeFamily.familyInteger ||
    LwTypeFamily.familyFloat ||
    LwTypeFamily.familyComplex ||
    LwTypeFamily.familyFixedPoint ||
    LwTypeFamily.familyEnum ||
    LwTypeFamily.familyBoolean ||
    LwTypeFamily.familyPicture ||
    LwTypeFamily.familyTimestamp ||
    LwTypeFamily.familyArray ||
    LwTypeFamily.familyCluster ||
    LwTypeFamily.familyVariant ||
    LwTypeFamily.familyWaveform ||
    LwTypeFamily.familyRefnum ||
    LwTypeFamily.familyClass ||
    LwTypeFamily.familyFunction ||
    LwTypeFamily.familyTypedef => false,
  }) {
    return switch (depth) {
      _textDepth => WireStyle.zigzag,
      _clusterDepth => WireStyle.chainLink,
      _wideDepth => WireStyle.chainLinkWide,
      _ => null,
    };
  }
  if (typeFamily(code) == LwTypeFamily.familyCluster) {
    return switch (depth) {
      _clusterDepth => WireStyle.braid,
      _wideDepth => WireStyle.braidWide,
      _ => null,
    };
  }
  if (code == LwTypeCode.clusterVariant) {
    return depth == _wideDepth ? WireStyle.braidDenseWide : null;
  }
  if (typeFamily(code) == LwTypeFamily.familyVariant) {
    return depth == _clusterDepth ? WireStyle.braidDense : null;
  }
  if (typeFamily(code) == LwTypeFamily.familyRefnum) {
    return switch (depth) {
      _scalarDepth => WireStyle.solid1px,
      _textDepth => WireStyle.solid2px,
      _ => null,
    };
  }
  return null;
}

WireStyle? measuredWireStyle(SceneWire wire) => wire.known.has(LwWireKnown.type)
    ? _measured[_cell(wire.depth, wire.typeCode)]
    : null;

WireStyle wireStyle(SceneWire wire) {
  final typed = wire.known.has(LwWireKnown.type);
  var style = measuredWireStyle(wire);
  if (style == null && typed) {
    final estimate = _estimate(wire.typeCode, wire.depth);
    if (estimate == WireStyle.solid1px ||
        estimate == WireStyle.solid2px ||
        estimate == WireStyle.dotted) {
      style = estimate;
    }
  }
  final dims = typed && wire.known.has(LwWireKnown.dimensions)
      ? wire.dimensions
      : 0;
  return style ??
      (typed && _boolean(wire.typeCode) && dims == 0
          ? WireStyle.dotted
          : dims >= 1
          ? WireStyle.solid2px
          : WireStyle.solid1px);
}

const Color kWireUnresolved = Color(0xFF8A8A8A);
const Color kWireErrorCluster = Color(0xFF666600);
const Color kWireRefnum = Color(0xFF006666);
const Color _floatColor = Color(0xFFFF6600);
const Color _integerColor = Color(0xFF0000FF);
const Color _stringColor = Color(0xFFFF00FF);
const Color _booleanColor = Color(0xFF006600);
const Color _pathColor = Color(0xFF006666);
const Color _functionColor = Color(0xFFE8C547);

Color typeCodeColor(int code) => switch (typeFamily(code)) {
  LwTypeFamily.familyFloat || LwTypeFamily.familyComplex => _floatColor,
  LwTypeFamily.familyInteger || LwTypeFamily.familyEnum => _integerColor,
  LwTypeFamily.familyString => _stringColor,
  LwTypeFamily.familyBoolean => _booleanColor,
  LwTypeFamily.familyPath => _pathColor,
  LwTypeFamily.familyOther ||
  LwTypeFamily.familyVoid ||
  LwTypeFamily.familyFixedPoint ||
  LwTypeFamily.familyPicture ||
  LwTypeFamily.familyTimestamp ||
  LwTypeFamily.familyArray ||
  LwTypeFamily.familyCluster ||
  LwTypeFamily.familyVariant ||
  LwTypeFamily.familyWaveform ||
  LwTypeFamily.familyRefnum ||
  LwTypeFamily.familyClass ||
  LwTypeFamily.familyFunction ||
  LwTypeFamily.familyTypedef ||
  LwTypeFamily.familyTag => kWireUnresolved,
};

Color clusterTint(List<int> members, {required bool errorCluster}) =>
    errorCluster
    ? kWireErrorCluster
    : members.any(
        (m) => !_numeric(m) && typeFamily(m) != LwTypeFamily.familyEnum,
      )
    ? _stringColor
    : kWireUnresolved;

Color sceneTypeColor(SceneType type) {
  final element = type.element;
  if (element != null) {
    if (element.members.isNotEmpty) {
      return clusterTint(element.members, errorCluster: element.errorCluster);
    }
    return typeCodeColor(element.code);
  }
  if (type.members.isNotEmpty) {
    return clusterTint(type.members, errorCluster: type.errorCluster);
  }
  return typeCodeColor(type.code);
}

Color? _signalColor(SceneWire wire) {
  if (!wire.known.has(LwWireKnown.type)) return null;
  final code = wire.typeCode;
  if (typeFamily(code) == LwTypeFamily.familyRefnum) return kWireRefnum;
  if (typeFamily(code) == LwTypeFamily.familyFunction) return _functionColor;
  return typeCodeColor(code);
}

Color? wireColor(SceneWire wire) {
  for (final c in [
    if (wire.netType case final t?) sceneTypeColor(t),
    if (wire.netCarries != 0) typeCodeColor(wire.netCarries),
    _signalColor(wire),
  ]) {
    if (c != null && c != kWireUnresolved) return c;
  }
  return null;
}

bool wireCarriesErrorCluster(SceneWire wire) =>
    wire.netFlags.has(LwNetFlags.netError);
