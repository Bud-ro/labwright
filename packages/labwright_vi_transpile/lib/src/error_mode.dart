import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'lv_type.dart';
import 'type_map.dart';

enum LvErrorMode {
  /// Error clusters leave the signature; a failing `error out` throws.
  exceptions,

  /// Error clusters stay values in the signature; nothing throws.
  threaded,
}

class LvTerminal {
  const LvTerminal(this.name, this.type, {this.isErrorCluster = false});

  final String name;

  final LvTypeMapping type;

  final bool isErrorCluster;
}

class LvSignature {
  const LvSignature({required this.carried, required this.throwsLvError, required this.elided});

  final List<LvTerminal> carried;

  final bool throwsLvError;

  final List<LvTerminal> elided;
}

LvSignature lvSignature(List<LvTerminal> terminals, LvErrorMode mode) {
  if (mode == LvErrorMode.threaded) {
    return LvSignature(carried: terminals, throwsLvError: false, elided: const []);
  }
  final elided = [
    for (final terminal in terminals)
      if (terminal.isErrorCluster) terminal,
  ];
  return LvSignature(
    carried: [
      for (final terminal in terminals)
        if (!terminal.isErrorCluster) terminal,
    ],
    throwsLvError: elided.isNotEmpty,
    elided: elided,
  );
}

List<LvTerminal> lvTerminals(LvType? conpane) {
  if (conpane == null || conpane.shape != LwTypeShape.typeFunction) return const [];
  final parameters = conpane.parameters;
  if (parameters.length != conpane.memberCount) return const [];
  return [
    for (final parameter in parameters)
      LvTerminal(parameter.label ?? '', mapLvType(parameter), isErrorCluster: isLvErrorCluster(parameter)),
  ];
}
