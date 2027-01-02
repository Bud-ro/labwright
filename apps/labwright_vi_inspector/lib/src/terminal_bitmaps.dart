import 'dart:ui';

import 'package:labwright_rsrc/labwright_rsrc.dart' show LwTone, lwCatalog;

/// The tone whose channels lie `catalog.pattern_mid_tone` of the way from [base]'s to white.
Color bdTerminalMid(Color base) => _toward(base, lwCatalog.patternMidTone);

/// The tone whose channels lie `catalog.pattern_light_tone` of the way from [base]'s to white.
Color bdTerminalLight(Color base) => _toward(base, lwCatalog.patternLightTone);

const int _full = 0xff;

Color _toward(Color base, LwTone tone) {
  int channel(double c) {
    final v = (c * _full).round();
    return v + (_full - v) * tone.part ~/ tone.whole;
  }

  return Color.fromARGB(
    _full,
    channel(base.r),
    channel(base.g),
    channel(base.b),
  );
}
