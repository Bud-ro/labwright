import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwConstantKind, LwTypeCodes;

import 'diagram_scene.dart';

const int _printableFirst = 0x20;
const int _printableEnd = 0x7f;
const int _hexRadix = 16;
const int _octalRadix = 8;
const int _binaryRadix = 2;

final RegExp _conversion = RegExp(r'^%[-+ #0]*\d*(?:\.\d+)?([a-zA-Z])');
final RegExp _formatParts = RegExp(r'^%([-+ #0]*)(\d*)(?:\.\d+)?([a-zA-Z])');

String? formatConversion(String? format) =>
    format == null ? null : _conversion.firstMatch(format)?.group(1);

String formatConstantValue(num value, String? format) {
  final match = format == null ? null : _formatParts.firstMatch(format);
  final radix = switch (match?.group(3)) {
    'x' || 'X' => _hexRadix,
    'o' => _octalRadix,
    'b' || 'B' => _binaryRadix,
    _ => null,
  };
  final whole = value is double && value == value.roundToDouble()
      ? value.toInt()
      : value;
  if (match != null && radix != null && whole is int && whole >= 0) {
    var text = whole.toRadixString(radix).toUpperCase();
    final width = int.tryParse(match.group(2) ?? '') ?? 0;
    if (match.group(1)!.contains('0') && text.length < width) {
      text = text.padLeft(width, '0');
    }
    return text;
  }
  return whole.toString();
}

String? sceneDrawnConstText(SceneObject? holder) {
  final text = holder?.constant?.string;
  if (text == null ||
      text.codeUnits.any(
        (code) => code < _printableFirst || code >= _printableEnd,
      )) {
    return null;
  }
  final trimmed = text.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<num>? sceneArrayNumbers(SceneConstant? constant) {
  if (constant == null ||
      constant.kind != LwConstantKind.array ||
      !_flatNumeric(constant.elementCode)) {
    return null;
  }
  final out = <num>[];
  for (final e in constant.elements) {
    final n = e.numeric;
    if (n == null) return null;
    out.add(n);
  }
  return out;
}

String? typeCodeGlyph(int code) => switch (code) {
  LwTypeCodes.i8 => 'I8',
  LwTypeCodes.i16 => 'I16',
  LwTypeCodes.i32 => 'I32',
  LwTypeCodes.i64 => 'I64',
  LwTypeCodes.u8 => 'U8',
  LwTypeCodes.u16 => 'U16',
  LwTypeCodes.u32 => 'U32',
  LwTypeCodes.u64 => 'U64',
  LwTypeCodes.sgl => 'SGL',
  LwTypeCodes.dbl => 'DBL',
  LwTypeCodes.ext => 'EXT',
  LwTypeCodes.complexSgl => 'CSG',
  LwTypeCodes.complexDbl => 'CDB',
  LwTypeCodes.complexExt => 'CXT',
  LwTypeCodes.boolean => 'TF',
  LwTypeCodes.string || LwTypeCodes.cString => 'abc',
  _ => null,
};

bool _flatNumeric(int? code) => switch (code) {
  LwTypeCodes.i8 ||
  LwTypeCodes.u8 ||
  LwTypeCodes.enumU8 ||
  LwTypeCodes.i16 ||
  LwTypeCodes.u16 ||
  LwTypeCodes.enumU16 ||
  LwTypeCodes.i32 ||
  LwTypeCodes.u32 ||
  LwTypeCodes.enumU32 ||
  LwTypeCodes.sgl ||
  LwTypeCodes.i64 ||
  LwTypeCodes.u64 ||
  LwTypeCodes.dbl => true,
  _ => false,
};

List<int>? sceneArrayDims(SceneConstant? constant) =>
    sceneArrayNumbers(constant) != null ||
        (constant?.kind == LwConstantKind.array &&
            constant?.elementCode == LwTypeCodes.string)
    ? constant!.dims
    : null;
