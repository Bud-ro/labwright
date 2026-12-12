import 'package:labwright_rsrc/labwright_rsrc.dart';

typedef PrimOp = LwPrimitive;

extension PrimOpNames on PrimOp {
  int get id => code;

  String get opName => row.name;

  LwNameBasis get basis => row.basis;
}

PrimOp? primOpOf(int id) => switch (PrimOp.of(id)) {
  final op? when op.basis != LwNameBasis.none => op,
  _ => null,
};

final List<PrimOp> primOps = [
  for (final op in PrimOp.values)
    if (op.basis != LwNameBasis.none) op,
];
