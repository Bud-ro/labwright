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

  bool get isArray => shape == LwTypeShape.typeArray;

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

  LvType? get element => isArray ? indexed(a) : null;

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

  bool get isTimestamp => code == LwTypeCodes.measureData && measureFlavor == LwMeasureFlavours.timeStamp;

  LvType? get resolved {
    LvType? type = this;
    for (var depth = 0; type != null && depth < kLvTypedefDepth; depth++) {
      if (!type.isTypedef) return type;
      type = type.base;
    }
    return null;
  }

  LvType? get clusterBase {
    LvType? type = this;
    for (var depth = 0; type != null && depth < kLvTypedefDepth; depth++) {
      if (type.isCluster) return type;
      if (!type.isTypedef) return null;
      type = type.base;
    }
    return null;
  }

  List<String> get className => isRefnum && refnumKind == LwRefnumKinds.classInstance ? texts : const [];

  int? get refnumDims {
    final own = resolved;
    if (own == null) return null;
    if (own.isRefnum) return 0;
    if (!own.isArray) return null;
    return element?.resolved?.isRefnum ?? false ? own.dimCount : null;
  }
}

const int kLvTypedefDepth = 8;

String lvUnpackShortText(int packed) {
  final codes = <int>[];
  for (var i = _packedBytes - 1; i >= 0; i--) {
    final code = packed >> (i * _byteBits) & _byteMask;
    if (code != 0 || codes.isNotEmpty) codes.add(code);
  }
  return String.fromCharCodes(codes);
}

const int _packedBytes = 4;

const int _byteBits = 8;

const int _byteMask = 0xff;

List<LvType> lvPoolTypes(RsrcDocument doc) {
  final pools = doc.typePools;
  for (var p = 0; p < pools.length; p++) {
    if (pools[p].grammar != LwTypeGrammar.pool) continue;
    final first = pools.typesFirst(p);
    return [for (var row = first; row < first + pools.typesCount(p); row++) LvType(doc, row)];
  }
  return const [];
}
