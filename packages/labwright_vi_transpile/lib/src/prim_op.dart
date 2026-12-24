import 'package:labwright_rsrc/labwright_rsrc.dart';

typedef PrimOp = LwPrimitive;

extension PrimOpNames on PrimOp {
  int get id => value;

  String get opName => LwCatalog.primitives[row].name;

  LwNameBasis get basis => LwCatalog.primitives[row].nameBasis;
}
