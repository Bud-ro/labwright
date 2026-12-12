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

const int _scalarDepth = 1;
const int _textDepth = 2;
const int _clusterDepth = 3;
const int _wideDepth = 4;

WireStyle? _measured(int depth, LwTypeCode code) => switch ((depth, code)) {
  (
    _scalarDepth,
    LwTypeCode.i32 ||
        LwTypeCode.i64 ||
        LwTypeCode.u8 ||
        LwTypeCode.u16 ||
        LwTypeCode.u32 ||
        LwTypeCode.u64 ||
        LwTypeCode.dbl ||
        LwTypeCode.refnum,
  ) =>
    WireStyle.solid1px,
  (
    _textDepth,
    LwTypeCode.i32 ||
        LwTypeCode.u8 ||
        LwTypeCode.u32 ||
        LwTypeCode.u64 ||
        LwTypeCode.refnum,
  ) =>
    WireStyle.solid2px,
  (_clusterDepth, LwTypeCode.i32) => WireStyle.hollowDouble,
  (_scalarDepth, LwTypeCode.boolean) => WireStyle.dotted,
  (_textDepth, LwTypeCode.boolean) => WireStyle.dottedAlternating,
  (_textDepth, LwTypeCode.string || LwTypeCode.path || LwTypeCode.tag) =>
    WireStyle.zigzag,
  (_clusterDepth, LwTypeCode.string || LwTypeCode.path) => WireStyle.chainLink,
  (_wideDepth, LwTypeCode.string) => WireStyle.chainLinkWide,
  (_clusterDepth, LwTypeCode.cluster) => WireStyle.braid,
  (_wideDepth, LwTypeCode.cluster) => WireStyle.braidWide,
  (_clusterDepth, LwTypeCode.variant) => WireStyle.braidDense,
  (_wideDepth, LwTypeCode.clusterVariant) => WireStyle.braidDenseWide,
  (_clusterDepth, LwTypeCode.map) => WireStyle.weave,
  _ => null,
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
  if (LwTypeCode.of(code) == LwTypeCode.clusterVariant) {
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
    ? switch (LwTypeCode.of(wire.typeCode)) {
        final code? => _measured(wire.depth, code),
        null => null,
      }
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
