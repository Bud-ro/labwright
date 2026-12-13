import 'package:labwright_rsrc/labwright_rsrc.dart';

typedef PrimOp = LwPrimitive;

extension PrimOpNames on PrimOp {
  int get id => code;

  String get opName => LwCatalogue.primitives.name(row);

  LwNameBasis get basis => LwCatalogue.primitives.basis(row);
}
