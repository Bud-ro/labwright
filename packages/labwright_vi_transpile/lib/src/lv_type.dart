import 'dart:convert';

import 'package:labwright_rsrc/labwright_rsrc.dart';

extension type const LvType._((RsrcDocument, int) _ref) {
  LvType(RsrcDocument doc, int row) : this._((doc, row));

  RsrcDocument get doc => _ref.$1;

  int get row => _ref.$2;

  static LvType? at(RsrcDocument doc, int row) => row == lwNone || row >= doc.types.length ? null : LvType(doc, row);

  int get code => doc.types.code(row);

  LwTypeShape get shape => doc.types[row].shape;

  String? get label => doc.types.hasLabel(row) == 0
      ? (isTypedef ? base?.label : null)
      : doc.text(doc.types.label(row), encoding: latin1);

  int get a => doc.types.a(row);

  int get b => doc.types.b(row);

  bool get isCluster => code == LwTypeCodes.cluster;

  bool get isArray => code == LwTypeCodes.array;

  bool get isRefnum => code == LwTypeCodes.refnum;

  bool get isTypedef => code == LwTypeCodes.typeDef && shape == LwTypeShape.typeTypedef;

  List<int> get words {
    final words = doc.words;
    final first = doc.types.wordsFirst(row);
    return [for (var i = 0; i < doc.types.wordsCount(row); i++) words.value(first + i)];
  }

  List<String> get texts {
    final texts = doc.texts;
    final first = doc.types.textsFirst(row);
    return [for (var i = 0; i < doc.types.textsCount(row); i++) doc.text(texts.text(first + i), encoding: latin1)];
  }

  int? get _pool {
    final pools = doc.typePools;
    for (var p = 0; p < pools.length; p++) {
      final first = pools.typesFirst(p);
      if (row >= first && row < first + pools.typesCount(p) + pools.nestedCount(p)) return p;
    }
    return null;
  }

  LvType? indexed(int index) {
    final pool = _pool;
    if (pool == null || index < 0 || index >= doc.typePools.typesCount(pool)) return null;
    return LvType(doc, doc.typePools.typesFirst(pool) + index);
  }

  LvType? get element => isArray && shape == LwTypeShape.typeArray ? indexed(a) : null;

  int get dimCount => doc.types.wordsCount(row);

  int get memberCount => doc.types.wordsCount(row);

  List<LvType> get _indexedWords => [
    for (final index in words)
      if (indexed(index) case final member?) member,
  ];

  List<LvType> get members => shape == LwTypeShape.typeCluster ? _indexedWords : const [];

  List<LvType> get parameters => shape == LwTypeShape.typeFunction ? _indexedWords : const [];

  List<String> get items => shape == LwTypeShape.typeEnum ? texts : const [];

  LvType? get base => isTypedef ? at(doc, b) : null;

  List<String> get qualifiedName => isTypedef ? texts : const [];

  int get measureFlavor => a;

  int get refnumKind => a;
}

List<LvType> lvPoolTypes(RsrcDocument doc) {
  final pools = doc.typePools;
  for (var p = 0; p < pools.length; p++) {
    if (pools[p].grammar != LwTypeGrammar.pool) continue;
    final first = pools.typesFirst(p);
    return [for (var row = first; row < first + pools.typesCount(p); row++) LvType(doc, row)];
  }
  return const [];
}
