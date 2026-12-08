import 'package:labwright_rsrc/testing.dart';
import 'package:labwright_vi_transpile/labwright_vi_transpile.dart';

List<int> pascal(String text) => [text.length, ...text.codeUnits];

List<int> _label(String text) => [...pascal(text), if (text.length.isEven) 0];

List<int> _descriptor(int code, List<int> body, {String? name}) {
  final rest = [name == null ? 0 : 0x40, code, ...body, if (name != null) ..._label(name)];
  return [(2 + rest.length) >> 8 & 0xff, (2 + rest.length) & 0xff, ...rest];
}

List<int> _bodyOf(int code) => switch (code) {
  >= LwTypeCodes.i8 && <= LwTypeCodes.complexExt => const [0],
  LwTypeCodes.string ||
  LwTypeCodes.path ||
  LwTypeCodes.picture ||
  LwTypeCodes.subString => const [0xff, 0xff, 0xff, 0xff],
  LwTypeCodes.refnum || LwTypeCodes.measureData || LwTypeCodes.function || LwTypeCodes.set => const [0, 0],
  LwTypeCodes.arrayDataPointer || LwTypeCodes.subArray => const [0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0],
  LwTypeCodes.alignmentMarker => const [0, 0],
  LwTypeCodes.repeatedBlock => const [0, 0, 0, 1, 0, 0],
  _ => const [],
};

List<int> scalar(int code, {String? name}) => _descriptor(code, _bodyOf(code), name: name);

List<int> measureData(int flavor, {String? name}) =>
    _descriptor(LwTypeCodes.measureData, [flavor >> 8 & 0xff, flavor & 0xff], name: name);

List<int> function(List<int> parameters) => _descriptor(LwTypeCodes.function, [
  parameters.length >> 8 & 0xff,
  parameters.length & 0xff,
  for (final p in parameters) ...[p >> 8 & 0xff, p & 0xff],
]);

List<int> cluster(List<int> members, {String? name}) => _descriptor(
  LwTypeCodes.cluster,
  [
    members.length >> 8 & 0xff,
    members.length & 0xff,
    for (final member in members) ...[member >> 8 & 0xff, member & 0xff],
  ],
  name: name,
);

List<int> enumeration(List<String> items, {int code = LwTypeCodes.enumU16, String? name}) {
  final body = [items.length >> 8 & 0xff, items.length & 0xff, for (final item in items) ...pascal(item)];
  return _descriptor(code, [...body, if (body.length.isOdd) 0, 0], name: name);
}

List<int> array(int elementIndex, int dimCount) => _descriptor(LwTypeCodes.array, [
  dimCount >> 8 & 0xff,
  dimCount & 0xff,
  for (var i = 0; i < dimCount; i++) ...[0xff, 0xff, 0xff, 0xff],
  elementIndex >> 8 & 0xff,
  elementIndex & 0xff,
]);

/// A typedef whose inline base is [baseBody] (`flags, code, body...`) labelled [name], naming
/// its control by [components] (the qualified name, outermost first), by default [name] alone.
List<int> typeDef(List<int> baseBody, String name, {List<String>? components}) {
  final base = _descriptor(baseBody[1], baseBody.sublist(2), name: name);
  base[1] += 4;
  final qualified = components ?? [name];
  return _descriptor(LwTypeCodes.typeDef, [
    0, 0, 0, 0, //
    0, 0, 0, qualified.length,
    for (final component in qualified) ...pascal(component),
    ...base,
  ]);
}

List<LvType> poolOf(List<List<int>> descriptors) => lvPoolTypes(
  RsrcDocument.parse(
    rsrcImage([
      FixtureSection('VCTP', [
        0, 0, 0, descriptors.length, //
        for (final descriptor in descriptors) ...descriptor,
        0, 0,
      ]),
    ]),
  ),
);

const int _codeMask = 0xff;
const int _depthShift = 8;
const int _depthMask = 0xf;

int? _scalarDepth(int code) => switch (code) {
  >= LwTypeCodes.i8 && <= LwTypeCodes.complexExt => 1,
  >= LwTypeCodes.enumU8 && <= LwTypeCodes.enumU32 => 1,
  LwTypeCodes.booleanU16 || LwTypeCodes.boolean => 1,
  LwTypeCodes.string || LwTypeCodes.path || LwTypeCodes.picture => 2,
  LwTypeCodes.cluster || LwTypeCodes.clusterVariant || LwTypeCodes.variant || LwTypeCodes.measureData => 3,
  _ => null,
};

LvSignal signal(int word) {
  final code = word & _codeMask, depth = word >> _depthShift & _depthMask;
  final base = _scalarDepth(code);
  return (
    typeCode: code,
    arrayDims: base == null ? (depth == 1 ? 0 : null) : (depth < base ? null : depth - base),
    depth: depth,
  );
}
