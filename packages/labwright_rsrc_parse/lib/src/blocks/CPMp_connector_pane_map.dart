import '../generated/block_views.dart';
import 'FPTD_front_panel_datalog_type.dart';

const _unassignedWord = 0xFFFF;

/// What a pane terminal is wired to.
sealed class ConnectorTerminal {
  const ConnectorTerminal();
}

/// The terminal is not assigned to any panel data item (the word `0xFFFF`).
final class UnassignedTerminal extends ConnectorTerminal {
  const UnassignedTerminal();
}

/// The terminal is wired to the panel data item [index] names, a member of the cluster
/// [ViFrontPanelType.panelItemsIn] returns.
final class PanelObjectTerminal extends ConnectorTerminal {
  const PanelObjectTerminal(this.index);

  final int index;

  @override
  bool operator ==(Object other) => other is PanelObjectTerminal && other.index == index;

  @override
  int get hashCode => index;
}

extension ViConnectorPaneMapTerminals on ViConnectorPaneMap {
  ConnectorTerminal operator [](int index) {
    final word = terminalAt(index);
    return word == _unassignedWord ? const UnassignedTerminal() : PanelObjectTerminal(word);
  }

  List<ConnectorTerminal> get terminals => [for (var i = 0; i < length; i++) this[i]];

  int get assignedCount {
    var n = 0;
    for (var i = 0; i < length; i++) {
      if (this[i] is PanelObjectTerminal) n++;
    }
    return n;
  }
}
