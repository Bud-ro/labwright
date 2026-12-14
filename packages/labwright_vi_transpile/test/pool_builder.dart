import 'package:labwright_rsrc/testing.dart';
import 'package:labwright_vi_transpile/labwright_vi_transpile.dart';

List<int> pascal(String text) => [text.length, ...text.codeUnits];

List<int> _label(String text) => [...pascal(text), if (text.length.isEven) 0];

List<int> _descriptor(int code, List<int> body, {String? name}) {
  final rest = [name == null ? 0 : 0x40, code, ...body, if (name != null) ..._label(name)];
  return [(2 + rest.length) >> 8 & 0xff, (2 + rest.length) & 0xff, ...rest];
}

bool _within(LwTypeCode? code, LwTypeCode first, LwTypeCode last) =>
    code != null && code.value >= first.value && code.value <= last.value;

List<int> _bodyOf(LwTypeCode? code) => switch (code) {
  _ when _within(code, LwTypeCode.i8, LwTypeCode.complexExt) => const [0],
  LwTypeCode.string || LwTypeCode.path || LwTypeCode.picture || LwTypeCode.subString => const [0xff, 0xff, 0xff, 0xff],
  LwTypeCode.refnum || LwTypeCode.measureData || LwTypeCode.function || LwTypeCode.set => const [0, 0],
  LwTypeCode.arrayDataPointer || LwTypeCode.subArray => const [0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0],
  LwTypeCode.alignmentMarker => const [0, 0],
  LwTypeCode.repeatedBlock => const [0, 0, 0, 1, 0, 0],
  _ => const [],
};

List<int> scalar(LwTypeCode code, {String? name}) => _descriptor(code.value, _bodyOf(code), name: name);

List<int> measureData(LwMeasureFlavour flavor, {String? name}) =>
    _descriptor(LwTypeCode.measureData.value, [flavor.value >> 8 & 0xff, flavor.value & 0xff], name: name);

List<int> function(List<int> parameters) => _descriptor(LwTypeCode.function.value, [
  parameters.length >> 8 & 0xff,
  parameters.length & 0xff,
  for (final p in parameters) ...[p >> 8 & 0xff, p & 0xff],
]);

List<int> cluster(List<int> members, {String? name}) => _descriptor(
  LwTypeCode.cluster.value,
  [
    members.length >> 8 & 0xff,
    members.length & 0xff,
    for (final member in members) ...[member >> 8 & 0xff, member & 0xff],
  ],
  name: name,
);

List<int> enumeration(List<String> items, {LwTypeCode code = LwTypeCode.enumU16, String? name}) {
  final body = [items.length >> 8 & 0xff, items.length & 0xff, for (final item in items) ...pascal(item)];
  return _descriptor(code.value, [...body, if (body.length.isOdd) 0, 0], name: name);
}

List<int> array(int elementIndex, int dimCount) => _descriptor(LwTypeCode.array.value, [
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
  return _descriptor(LwTypeCode.typeDef.value, [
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

int? _scalarDepth(LwTypeCode? code) => switch (code) {
  _ when _within(code, LwTypeCode.i8, LwTypeCode.complexExt) => 1,
  _ when _within(code, LwTypeCode.enumU8, LwTypeCode.enumU32) => 1,
  LwTypeCode.booleanU16 || LwTypeCode.boolean => 1,
  LwTypeCode.string || LwTypeCode.path || LwTypeCode.picture => 2,
  LwTypeCode.cluster || LwTypeCode.clusterVariant || LwTypeCode.variant || LwTypeCode.measureData => 3,
  _ => null,
};

LvSignal signal(int word) {
  final code = word & _codeMask, depth = word >> _depthShift & _depthMask;
  final base = _scalarDepth(LwTypeCode.of(code));
  return (
    typeCode: code,
    arrayDims: base == null ? (depth == 1 ? 0 : null) : (depth < base ? null : depth - base),
    depth: depth,
  );
}
