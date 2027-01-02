import 'package:labwright_rsrc/labwright_rsrc.dart';

enum LvArithmeticHazard {
  unsignedCompare(
    operators: ['<', '<=', '>', '>='],
    remedy: r'(a ^ -0x8000000000000000).compareTo(b ^ -0x8000000000000000)',
  ),

  unsignedDivide(operators: ['~/', '%'], remedy: 'BigInt-backed unsigned division helper'),

  unsignedShiftRight(operators: ['>>'], remedy: '>>>'),

  unsignedFormat(operators: ['toString', 'toDouble', 'toRadixString'], remedy: 'BigInt.from(a).toUnsigned(64)'),

  floatNarrowing(operators: ['+', '-', '*', '/'], remedy: '(Float32List(1)..[0] = value)[0]');

  const LvArithmeticHazard({required this.operators, required this.remedy});

  final List<String> operators;

  final String remedy;
}

enum LvNumericKind {
  i8(code: LwTypeCode.i8, glyph: 'I8', typedListType: 'Int8List', bits: 8),
  i16(code: LwTypeCode.i16, glyph: 'I16', typedListType: 'Int16List', bits: 16),
  i32(code: LwTypeCode.i32, glyph: 'I32', typedListType: 'Int32List', bits: 32),

  i64(code: LwTypeCode.i64, glyph: 'I64', typedListType: 'Int64List', bits: 64),

  u8(code: LwTypeCode.u8, glyph: 'U8', typedListType: 'Uint8List', bits: 8, signed: false),
  u16(code: LwTypeCode.u16, glyph: 'U16', typedListType: 'Uint16List', bits: 16, signed: false),
  u32(code: LwTypeCode.u32, glyph: 'U32', typedListType: 'Uint32List', bits: 32, signed: false),

  u64(
    code: LwTypeCode.u64,
    glyph: 'U64',
    typedListType: 'Uint64List',
    bits: 64,
    signed: false,
    hazards: [
      LvArithmeticHazard.unsignedCompare,
      LvArithmeticHazard.unsignedDivide,
      LvArithmeticHazard.unsignedShiftRight,
      LvArithmeticHazard.unsignedFormat,
    ],
  ),

  sgl(
    code: LwTypeCode.sgl,
    glyph: 'SGL',
    typedListType: 'Float32List',
    bits: 32,
    isFloat: true,
    hazards: [LvArithmeticHazard.floatNarrowing],
  ),

  dbl(code: LwTypeCode.dbl, glyph: 'DBL', typedListType: 'Float64List', bits: 64, isFloat: true);

  const LvNumericKind({
    required this.code,
    required this.glyph,
    required this.typedListType,
    required this.bits,
    this.signed = true,
    this.isFloat = false,
    this.hazards = const [],
  });

  final LwTypeCode code;

  final String glyph;

  final String typedListType;

  final int bits;

  final bool signed;

  final bool isFloat;

  final List<LvArithmeticHazard> hazards;

  bool get needsWrap => wrap('x') != 'x';

  String? get maskLiteral =>
      signed || isFloat || bits == 64 ? null : '0x${((1 << bits) - 1).toRadixString(16).toUpperCase()}';

  String wrap(String expression) {
    if (isFloat) {
      return bits == 64 ? expression : '(Float32List(1)..[0] = $expression)[0]';
    }
    if (bits == 64) return expression;
    if (!signed) return '($expression) & ${maskLiteral!}';
    return '($expression) << ${64 - bits} >> ${64 - bits}';
  }

  static LvNumericKind? ofCode(LwTypeCode? code) => _byCode[code];

  static final Map<LwTypeCode, LvNumericKind> _byCode = {for (final kind in values) kind.code: kind};
}
