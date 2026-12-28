import 'package:labwright_rsrc/labwright_rsrc.dart'
    show LwConstantKind, LwTypeCode, LwTypeCodeFamily;

import 'diagram_scene.dart';
import 'type_kind.dart';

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
  if (value is double && !value.isFinite) {
    return value.isNaN ? 'NaN' : (value < 0 ? '-Inf' : 'Inf');
  }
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

String? typeCodeGlyph(int code) => switch (LwTypeCode.of(code)) {
  LwTypeCode.i8 => 'I8',
  LwTypeCode.i16 => 'I16',
  LwTypeCode.i32 => 'I32',
  LwTypeCode.i64 => 'I64',
  LwTypeCode.u8 => 'U8',
  LwTypeCode.u16 => 'U16',
  LwTypeCode.u32 => 'U32',
  LwTypeCode.u64 => 'U64',
  LwTypeCode.sgl => 'SGL',
  LwTypeCode.dbl => 'DBL',
  LwTypeCode.ext => 'EXT',
  LwTypeCode.complexSgl => 'CSG',
  LwTypeCode.complexDbl => 'CDB',
  LwTypeCode.complexExt => 'CXT',
  LwTypeCode.boolean => 'TF',
  LwTypeCode.string || LwTypeCode.cString => 'abc',
  _ => null,
};

bool _flatNumeric(int? code) => switch (typeFamily(code ?? 0)) {
  LwTypeCodeFamily.integer ||
  LwTypeCodeFamily.enum$ ||
  LwTypeCodeFamily.float => true,
  LwTypeCodeFamily.other ||
  LwTypeCodeFamily.void$ ||
  LwTypeCodeFamily.complex ||
  LwTypeCodeFamily.fixedPoint ||
  LwTypeCodeFamily.boolean ||
  LwTypeCodeFamily.string ||
  LwTypeCodeFamily.path ||
  LwTypeCodeFamily.picture ||
  LwTypeCodeFamily.timestamp ||
  LwTypeCodeFamily.array ||
  LwTypeCodeFamily.cluster ||
  LwTypeCodeFamily.variant ||
  LwTypeCodeFamily.waveform ||
  LwTypeCodeFamily.refnum ||
  LwTypeCodeFamily.class$ ||
  LwTypeCodeFamily.function ||
  LwTypeCodeFamily.typedef ||
  LwTypeCodeFamily.tag => false,
};

List<int>? sceneArrayDims(SceneConstant? constant) =>
    sceneArrayNumbers(constant) != null ||
        (constant?.kind == LwConstantKind.array &&
            constant?.elementCode == LwTypeCode.string.value)
    ? constant!.dims
    : null;
