import 'package:labwright_rsrc/labwright_rsrc.dart';

extension type const PrimOp._(int _index) {
  static final List<LwCatalogPrimitive> _catalog = lwCatalog.primitives;

  static final List<String> _names = [for (final primitive in _catalog) primitive.name];

  static final List<PrimOp> values = [for (var index = 0; index < _catalog.length; index++) PrimOp._(index)];

  static final Map<int, PrimOp> _byId = {for (final op in values) op.id: op};

  static final Map<String, PrimOp> _byName = {for (final op in values) op.opName: op};

  static PrimOp? of(int id) => _byId[id];

  static PrimOp named(String name) =>
      _byName[name] ?? (throw ArgumentError.value(name, 'name', 'names no built-in function of the catalog'));

  int get id => _catalog[_index].id;

  String get opName => _names[_index];
}
