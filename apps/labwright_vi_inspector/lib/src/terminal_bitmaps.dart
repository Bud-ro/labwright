import 'dart:ui';

import 'package:labwright_rsrc/labwright_rsrc.dart' show lwCatalog;

/// The tone whose channels lie `catalog.terminal_mid_tenths` tenths of the way from [base]'s to white.
Color bdTerminalMid(Color base) => _toward(base, lwCatalog.terminalMidTenths);

/// The tone whose channels lie `catalog.terminal_light_tenths` tenths of the way from [base]'s to white.
Color bdTerminalLight(Color base) =>
    _toward(base, lwCatalog.terminalLightTenths);

const int _tenths = 10;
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
