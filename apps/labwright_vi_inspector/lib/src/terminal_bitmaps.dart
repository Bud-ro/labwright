import 'dart:ui';

import 'package:labwright_rsrc/labwright_rsrc.dart' show LwTypeCode, lwCatalog;

/// The picture of a block diagram terminal of one type: [rows] of B in the terminal's color, M in [bdTerminalMid]
/// and L in [bdTerminalLight] of it, X black and . white.
class BdTerminalArt {
  const BdTerminalArt(this.rows);

  final List<String> rows;
}

/// The tone whose channels lie 3 tenths of the way from [base]'s to white.
Color bdTerminalMid(Color base) => _toward(base, _midTenths);

/// The tone whose channels lie 7 tenths of the way from [base]'s to white.
Color bdTerminalLight(Color base) => _toward(base, _lightTenths);

const int _tenths = 10;
const int _midTenths = 3;
const int _lightTenths = 7;
const int _columns = 32;
const int _full = 0xff;

Color _toward(Color base, int tenths) {
  int channel(double c) {
    final v = (c * _full).round();
    return v + (_full - v) * tenths ~/ _tenths;
  }

  return Color.fromARGB(
    _full,
    channel(base.r),
    channel(base.g),
    channel(base.b),
  );
}

final Map<(LwTypeCode, LwTypeCode, bool), BdTerminalArt> _pictures = {
  for (final t in lwCatalog.terminalPictures)
    (t.code, t.element, t.indicator): BdTerminalArt([
      for (var i = 0; i < t.rows.length; i += _columns)
        t.rows.substring(i, i + _columns),
    ]),
};

/// The picture `catalog.terminal_pictures` gives for a terminal of type [type], of elements [element] where it is an
/// array, that is an indicator where [indicator] says.
BdTerminalArt? bdTerminalArtFor(
  int type, {
  int? element,
  required bool indicator,
}) =>
    _pictures[(
      LwTypeCode(type),
      LwTypeCode(element ?? LwTypeCode.void$.value),
      indicator,
    )];
