import 'package:labwright_rsrc/labwright_rsrc.dart' show LwPrimitiveFlags;

const int _optionKeyBase = -0x1800000000000000;
const int _optionShift = 8;
const int _variantTerminalMask = 0xff;
const int _variantClassShift = 8;
const int _variantKeyBase = -0x100000;
const int _variantRowsKeyBase = -0x2000000;
const int _variantRowsShift = 36;
const int _versionKeyBase = -0x2000000000000000;
const int _keyBias = 0x20000000000000;
const int _versionShift = 7;
const int _versionMask = 0x7f;
const int _hexRadix = 16;
const int _optionIndexMask = 0xff;
const int _variantRowsMask = 0xfffffffff;

int primIconVersionKey(int baseKey, int fromMajor) =>
    _versionKeyBase -
    (((baseKey + _keyBias) << _versionShift) | (fromMajor & _versionMask));

(int, int)? primIconVersionOf(int key) {
  if (key > _versionKeyBase) return null;
  final packed = _versionKeyBase - key;
  return ((packed >> _versionShift) - _keyBias, packed & _versionMask);
}

(int, PrimIconOption)? primIconOptionOf(int key) {
  if (key > _optionKeyBase || key <= _versionKeyBase) return null;
  final packed = _optionKeyBase - key;
  return (
    packed >> _optionShift,
    PrimIconOption.values[packed & _optionIndexMask],
  );
}

String primIconName(int key) {
  if (primIconVersionOf(key) case (final base, final from)) {
    return '${primIconName(base)}_from$from';
  }
  if (primIconOptionOf(key) case (final id, final option)) {
    return 'prim${id}_${option.suffix}';
  }
  if (key >= 0) return 'prim$key';
  if (key > _variantKeyBase) return 'class0x${(-key).toRadixString(_hexRadix)}';
  if (key > _variantRowsKeyBase) {
    final packed = _variantKeyBase - key;
    return 'class0x${(packed >> _variantClassShift).toRadixString(_hexRadix)}'
        '_t${packed & _variantTerminalMask}';
  }
  final packed = _variantRowsKeyBase - key;
  final rows = packed & _variantRowsMask;
  final variant = packed >> _variantRowsShift;
  return 'class0x${(variant >> _variantClassShift).toRadixString(_hexRadix)}'
      '_t${variant & _variantTerminalMask}_r${rows.toRadixString(_hexRadix)}';
}

int? parsePrimIconName(String name) {
  final suffixes = PrimIconOption.values.map((o) => o.suffix).join('|');
  final match = RegExp(
    '^(prim|class0x)([0-9a-f]+)(?:_t(\\d+)(?:_r([0-9a-f]+))?)?'
    '(?:_($suffixes))?(?:_from(\\d+))?\$',
  ).firstMatch(name);
  if (match == null) return null;
  final isPrim = match.group(1) == 'prim';
  final number = int.parse(match.group(2)!, radix: isPrim ? 10 : _hexRadix);
  final terms = match.group(3);
  final rows = match.group(4);
  final suffix = match.group(5);
  final from = match.group(6);
  if (suffix != null && (!isPrim || terms != null || from != null)) {
    return null;
  }
  final base = isPrim
      ? number
      : terms == null
      ? -number
      : classVariantKeyOf(
          number,
          int.parse(terms),
          rows: rows == null ? 0 : int.parse(rows, radix: _hexRadix),
        );
  if (suffix != null) {
    return primIconOptionKeyOf(base, PrimIconOption.bySuffix(suffix)!);
  }
  return from == null ? base : primIconVersionKey(base, int.parse(from));
}

enum PrimIconOption {
  lines('Read from Text File', 'lines'),
  legacyData('Type Cast', '4x');

  const PrimIconOption(this.primitive, this.suffix);

  final String primitive;

  final String suffix;

  bool on(LwPrimitiveFlags flags) => switch (this) {
    lines => flags.readLines,
    legacyData => flags.convertLegacy,
  };

  static PrimIconOption? bySuffix(String suffix) {
    for (final option in values) {
      if (option.suffix == suffix) return option;
    }
    return null;
  }
}

int primIconOptionKeyOf(int primResId, PrimIconOption option) =>
    _optionKeyBase - ((primResId << _optionShift) | option.index);

int classVariantKeyOf(int classCode, int terminals, {int rows = 0}) {
  final packed =
      (classCode << _variantClassShift) | (terminals & _variantTerminalMask);
  return rows == 0
      ? _variantKeyBase - packed
      : _variantRowsKeyBase - ((packed << _variantRowsShift) | rows);
}

bool isPrimitiveIconKey(int key) => key >= 0 || primIconOptionOf(key) != null;
