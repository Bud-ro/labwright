import 'package:labwright_rsrc/labwright_rsrc.dart';

extension type const LvType._((RsrcDocument, int) _ref) {
  LvType(RsrcDocument doc, int row) : this._((doc, row));

  RsrcDocument get doc => _ref.$1;

  int get row => _ref.$2;

  static LvType? at(RsrcDocument doc, int row) => row == lwNone || row >= doc.types.length ? null : LvType(doc, row);

  int get rawCode => doc.types.code(row);

  LwTypeCode? get code => LwTypeCode.of(rawCode);

  LwTypeShape get shape => doc.types[row].shape;

  String? get label => doc.types.hasLabel(row) == 0 ? (isTypedef ? base?.label : null) : doc.text(doc.types.label(row));

  int get a => doc.types.a(row);

  int get b => doc.types.b(row);

  bool get isCluster => code == LwTypeCode.cluster;

  bool get isArray => shape == LwTypeShape.typeArray;

  bool get isRefnum => code == LwTypeCode.refnum;

  bool get isTypedef => code == LwTypeCode.typeDef && shape == LwTypeShape.typeTypedef;

  List<String> get texts {
    final texts = doc.texts;
    final first = doc.types.textsFirst(row);
    return [for (var i = 0; i < doc.types.textsCount(row); i++) doc.text(texts.text(first + i))];
  }

  LvType? get element => isArray ? at(doc, doc.typeViews.element(row)) : null;

  int get dimCount => doc.types.wordsCount(row);

  int get memberCount => doc.types.wordsCount(row);

  List<LvType> get _viewMembers {
    final views = doc.typeViews;
    final members = doc.typeMembers;
    final first = views.membersFirst(row);
    return [
      for (var m = first; m < first + views.membersCount(row); m++)
        if (at(doc, members.type(m)) case final member?) member,
    ];
  }

  List<LvType> get members => shape == LwTypeShape.typeCluster ? _viewMembers : const [];

  List<LvType> get parameters => shape == LwTypeShape.typeFunction ? _viewMembers : const [];

  List<String> get items => shape == LwTypeShape.typeEnum ? texts : const [];

  LvType? get base => isTypedef ? at(doc, b) : null;

  List<String> get qualifiedName => isTypedef ? texts : const [];

  LwMeasureFlavour? get measureFlavor => LwMeasureFlavour.of(a);

  LwRefnumKind? get refnumKind => LwRefnumKind.of(a);

  bool get isTimestamp => code == LwTypeCode.measureData && measureFlavor == LwMeasureFlavour.timeStamp;

  LvType? get resolved {
    final type = LvType(doc, doc.typeViews.resolved(row));
    return type.isTypedef ? null : type;
  }

  LvType? get clusterBase => resolved?.isCluster ?? false ? resolved : null;

  List<String> get className => isRefnum && refnumKind == LwRefnumKind.classInstance ? texts : const [];

  int? get refnumDims {
    final own = resolved;
    if (own == null) return null;
    if (own.isRefnum) return 0;
    if (!own.isArray) return null;
    return element?.resolved?.isRefnum ?? false ? own.dimCount : null;
  }
}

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
