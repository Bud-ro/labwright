import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'numeric.dart';
import 'type_map.dart';

class LvWireType {
  LvWireType._({required this.dims, required this.element, required this.value});

  /// A scalar wire of [type].
  LvWireType.scalarOf(LvTypeMapping type) : this._(dims: 0, element: type, value: type);

  factory LvWireType.of(LvTypeMapping element, int dims) => LvWireType._(
    dims: dims,
    element: element,
    value: dims == 0 || !element.isMapped ? element : LvTypeMapping.array(element, dims),
  );

  final LvTypeMapping element;

  final LvTypeMapping value;

  final int dims;

  LvNumericKind? get numeric => element.numeric;

  bool get isMapped => value.isMapped;

  List<LvTypeDecl> get declarations => value.declarations;

  String? get dartType => value.dartType;

  LvCarrier? get carrier => value.carrier;

  String get elementListType => lvArrayDartType(element, 1);

  bool get isErrorCluster => dims == 0 && value.carrier == LvCarrier.error;

  LvWireType get scalar => dims == 0 ? this : LvWireType._(dims: 0, element: element, value: element);
}

LvWireType lvWireTypeOf(LwType type, LvDeclarations declarations, LwDoc? Function(List<String>) classData) {
  final array = type.resolved.array;
  final element = array?.element ?? type;
  final className = element.resolved.refnum?.class$?.name.toList() ?? const <String>[];
  return LvWireType.of(
    className.isEmpty
        ? mapLvType(element, 0, declarations)
        : lvClassObjectType(className, classData(className), declarations),
    array?.dimensions.length ?? 0,
  );
}
