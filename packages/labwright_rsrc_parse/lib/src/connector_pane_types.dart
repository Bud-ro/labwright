import 'blocks/VCTP_type_pool.dart';
import 'generated/block_views.dart';

ViType? _topLevel(ViTypePool pool, int typeIndex) {
  final top = typeIndex - 1;
  return top >= 0 && top < pool.topLevelCount ? pool.types[pool.topLevelIndexAt(top)] : null;
}

extension ViConnectorPaneIndexType on ViConnectorPaneIndex {
  ViType? resolve(ViTypePool pool) => _topLevel(pool, typeIndex);
}

extension ViConnectorPaneInlineType on ViConnectorPaneInline {
  ViType get type => pool.types[pool.topLevelIndexAt(0)];
}

extension ViConnectorPaneType on ViConnectorPane {
  ViType? typeIn(ViTypePool? pool) => switch (this) {
    final ViConnectorPaneIndex index => pool == null ? null : index.resolve(pool),
    final ViConnectorPaneInline inline => inline.type,
  };
}

extension ViFrontPanelTypeIndexType on ViFrontPanelTypeIndex {
  ViType? resolve(ViTypePool pool) => _topLevel(pool, typeIndex);
}

extension ViFrontPanelTypeInlineType on ViFrontPanelTypeInline {
  ViType get type => pool.types[pool.topLevelIndexAt(0)];
}

extension ViFrontPanelTypes on ViFrontPanelType {
  ViType? typeIn(ViTypePool? pool) => switch (this) {
    final ViFrontPanelTypeIndex index => pool == null ? null : index.resolve(pool),
    final ViFrontPanelTypeInline inline => inline.type,
    ViFrontPanelTypeLabview7() => null,
  };

  ViClusterType? panelItemsIn(ViTypePool? pool) {
    final self = this;
    final types = self is ViFrontPanelTypeInline ? self.pool.types : pool?.types;
    final refnum = typeIn(pool);
    if (types == null ||
        refnum is! ViRefnumType ||
        refnum.refnumKind != ViRefnumKind.dataLog ||
        refnum.clientCount != 1) {
      return null;
    }
    final record = types[refnum.clientIndexAt(0)];
    if (record is! ViClusterType || record.memberCount != 2) return null;
    return switch (types[record.memberIndexAt(1)]) {
      final ViClusterType items => items,
      _ => null,
    };
  }
}
