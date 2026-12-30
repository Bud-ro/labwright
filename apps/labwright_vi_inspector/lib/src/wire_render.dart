import 'dart:ui' show Color;

import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwTypeFamily, LwObject, LwWireSignalKind, LwType, LwTypeCode;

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
  broken,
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
  LwTypeFamily.integer || LwTypeFamily.float || LwTypeFamily.complex => true,
  _ => false,
};

bool _boolean(int code) => typeFamily(code) == LwTypeFamily.boolean;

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
    LwTypeFamily.string || LwTypeFamily.path || LwTypeFamily.tag => true,
    _ => false,
  }) {
    return switch (depth) {
      _textDepth => WireStyle.zigzag,
      _clusterDepth => WireStyle.chainLink,
      _wideDepth => WireStyle.chainLinkWide,
      _ => null,
    };
  }
  if (typeFamily(code) == LwTypeFamily.cluster) {
    return switch (depth) {
      _clusterDepth => WireStyle.braid,
      _wideDepth => WireStyle.braidWide,
      _ => null,
    };
  }
  if (LwTypeCode(code) == LwTypeCode.clusterVariant) {
    return depth == _wideDepth ? WireStyle.braidDenseWide : null;
  }
  if (typeFamily(code) == LwTypeFamily.variant) {
    return depth == _clusterDepth ? WireStyle.braidDense : null;
  }
  if (typeFamily(code) == LwTypeFamily.refnum) {
    return switch (depth) {
      _scalarDepth => WireStyle.solid1px,
      _textDepth => WireStyle.solid2px,
      _ => null,
    };
  }
  return null;
}

LwWireSignalKind _kind(LwObject wire) => wire.wire!.lastSignalKind;

WireStyle? measuredWireStyle(LwObject wire) {
  final kind = _kind(wire);
  if (kind.bits == 0) return null;
  return _measured(kind.depth, kind.code);
}

WireStyle wireStyle(LwObject wire) {
  if (wire.wire!.broken) return WireStyle.broken;
  final kind = _kind(wire);
  final typed = kind.bits != 0;
  var style = measuredWireStyle(wire);
  final code = kind.code.value;
  if (style == null && typed) {
    final estimate = _estimate(code, kind.depth);
    if (estimate == WireStyle.solid1px ||
        estimate == WireStyle.solid2px ||
        estimate == WireStyle.dotted) {
      style = estimate;
    }
  }
  final dims = wire.wire!.dimensions;
  return style ??
      (typed && _boolean(code) && dims == 0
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
  LwTypeFamily.float || LwTypeFamily.complex => _floatColor,
  LwTypeFamily.integer || LwTypeFamily.enumeration => _integerColor,
  LwTypeFamily.string => _stringColor,
  LwTypeFamily.boolean => _booleanColor,
  LwTypeFamily.path => _pathColor,
  LwTypeFamily.other || LwTypeFamily.void$ || _ => kWireUnresolved,
};

Color clusterTint(List<int> members, {required bool errorCluster}) =>
    errorCluster
    ? kWireErrorCluster
    : members.any(
        (m) => !_numeric(m) && typeFamily(m) != LwTypeFamily.enumeration,
      )
    ? _stringColor
    : kWireUnresolved;

Color _typeColor(LwType type, {bool element = true}) {
  final r = type.resolved;
  final e = element ? type.array?.element : null;
  if (e != null) {
    final members = sceneMemberCodes(e.resolved);
    if (members.isNotEmpty) {
      return clusterTint(members, errorCluster: e.errorCluster);
    }
    return typeCodeColor(e.resolved.code.value);
  }
  final members = sceneMemberCodes(r);
  if (members.isNotEmpty) {
    return clusterTint(members, errorCluster: type.errorCluster);
  }
  return typeCodeColor(r.code.value);
}

Color? _signalColor(LwObject wire) {
  final kind = _kind(wire);
  if (kind.bits == 0) return null;
  final code = kind.code.value;
  if (typeFamily(code) == LwTypeFamily.refnum) return kWireRefnum;
  if (typeFamily(code) == LwTypeFamily.function) return _functionColor;
  return typeCodeColor(code);
}

Color? wireColor(LwObject wire) {
  final w = wire.wire!;
  final net = w.net?.wire?.type ?? w.type;
  for (final c in [if (net != null) _typeColor(net), _signalColor(wire)]) {
    if (c != null && c != kWireUnresolved) return c;
  }
  return null;
}

bool wireCarriesErrorCluster(LwObject wire) {
  final w = wire.wire!;
  for (final t in [...w.terminals, ...?w.net?.wire?.terminals]) {
    final type = t?.typeDescIndex ?? t?.terminalHolder?.dcoRef?.typeDescIndex;
    if (type != null && type.errorCluster) return true;
  }
  return false;
}
