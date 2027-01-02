import 'package:labwright_rsrc/testing.dart';
import 'package:labwright_vi_transpile/labwright_vi_transpile.dart';

List<int> pascal(String text) => [text.length, ...text.codeUnits];

List<int> _label(String text) => [...pascal(text), if (text.length.isEven) 0];

List<int> _descriptor(int code, List<int> body, {String? name}) {
  final rest = [name == null ? 0 : 0x40, code, ...body, if (name != null) ..._label(name)];
  return [(2 + rest.length) >> 8 & 0xff, (2 + rest.length) & 0xff, ...rest];
}

bool _within(LwTypeCode code, LwTypeCode first, LwTypeCode last) =>
    code.value >= first.value && code.value <= last.value;

List<int> _bodyOf(LwTypeCode code) => switch (code) {
  _ when _within(code, LwTypeCode.i8, LwTypeCode.complexExt) => const [0],
  LwTypeCode.string || LwTypeCode.path || LwTypeCode.picture || LwTypeCode.subString => const [0xff, 0xff, 0xff, 0xff],
  LwTypeCode.refnum || LwTypeCode.measureData || LwTypeCode.set || LwTypeCode.alignmentMarker => const [0, 0],
  LwTypeCode.function => const [0, 0, 0, 0, 0, 0, 0, 0],
  LwTypeCode.arrayDataPointer || LwTypeCode.subArray => const [0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0],
  LwTypeCode.repeatedBlock => const [0, 0, 0, 1, 0, 0],
  _ => const [],
};

List<int> scalar(LwTypeCode code, {String? name}) => _descriptor(code.value, _bodyOf(code), name: name);

List<int> measureData(LwMeasureFlavor flavor, {String? name}) =>
    _descriptor(LwTypeCode.measureData.value, [flavor.value >> 8 & 0xff, flavor.value & 0xff], name: name);

List<int> function(List<int> parameters) => _descriptor(LwTypeCode.function.value, [
  parameters.length >> 8 & 0xff,
  parameters.length & 0xff,
  for (final p in parameters) ...[p >> 8 & 0xff, p & 0xff],
  0, 0, 0, 0, //
  for (final _ in parameters) ...[0, 0, 0, 0],
  0, 0,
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

List<int> typeDef(List<int> baseBody, String name, {List<String>? components}) {
  final base = _descriptor(baseBody[1], baseBody.sublist(2), name: name);
  base[1] += 4;
  final qualified = components ?? [name];
  return _descriptor(LwTypeCode.typedef.value, [
    0, 0, 0, 0, //
    0, 0, 0, qualified.length,
    for (final component in qualified) ...pascal(component),
    ...base,
  ]);
}

final List<LwDocument> _held = [];

List<LwType> poolOf(List<List<int>> descriptors) {
  final document = LwDocument.parse(
    rsrcImage([
      const FixtureSection('DTHP', [0, 0]),
      FixtureSection('VCTP', [
        0, 0, 0, descriptors.length, //
        for (final descriptor in descriptors) ...descriptor,
        0, 0,
      ]),
    ]),
  );
  _held.add(document);
  final types = document.doc.vi?.types.list ?? const <LwType>[];
  if (types.length != descriptors.length) throw StateError('the pool did not decode');
  return types;
}

const int _codeMask = 0xff;
const int _depthShift = 8;
const int _depthMask = 0xf;

int? _scalarDepth(LwTypeCode code) => switch (code) {
  _ when _within(code, LwTypeCode.i8, LwTypeCode.complexExt) => 1,
  _ when _within(code, LwTypeCode.enumU8, LwTypeCode.enumU32) => 1,
  LwTypeCode.booleanU16 || LwTypeCode.boolean => 1,
  LwTypeCode.string || LwTypeCode.path || LwTypeCode.picture => 2,
  LwTypeCode.cluster || LwTypeCode.clusterVariant || LwTypeCode.variant || LwTypeCode.measureData => 3,
  _ => null,
};

LvWireType wireOf(int word) {
  final code = LwTypeCode(word & _codeMask), depth = word >> _depthShift & _depthMask;
  final dims = depth - (_scalarDepth(code) ?? depth);
  if (dims < 0) return LvWireType.scalarOf(const LvTypeMapping.unmapped('the word gives no dimensions'));
  return LvWireType.of(mapLvType(poolOf([scalar(code)]).single), dims);
}
