import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

void main() {
  test('HeapOpcode catalog: byte mapping, uniqueness, isDecoded flags', () {
    const rows = <(int, HeapOpcode, bool?)>[
      (0x2d, HeapOpcode.bounds, true),
      (0x1f, HeapOpcode.size, null),
      (0x2e, HeapOpcode.stringTable, null),
      (0x22, HeapOpcode.caption, null),
      (0x19, HeapOpcode.description, null),
      (0x5f, HeapOpcode.docBounds, true),
      (0x27, HeapOpcode.plotName, true),
      (0x74, HeapOpcode.formatString, true),
      (0x26, HeapOpcode.rect26, false),
      (0x23, HeapOpcode.rect23, false),
      (0x20, HeapOpcode.itemLabel, null),
      (0xc4, HeapOpcode.symbolName, null),
      (0xb6, HeapOpcode.methodName, true),
      (0x4a, HeapOpcode.typeBounds, null),
      (0xa4, HeapOpcode.path, null),
      (0x44, HeapOpcode.container44, null),
      (0x4c, HeapOpcode.dBounds, null),
    ];
    for (final (byte, op, decoded) in rows) {
      expect(HeapOpcode.fromByte(byte), op, reason: '0x${byte.toRadixString(16)}');
      if (decoded != null) expect(op.isDecoded, decoded, reason: op.name);
    }
    expect(HeapOpcode.fromByte(0xAB), HeapOpcode.unknown, reason: 'uncatalogued byte -> unknown');
    expect(HeapOpcode.unknown.isDecoded, isFalse);
    final bytes = HeapOpcode.values.where((o) => o != HeapOpcode.unknown).map((o) => o.byte).toList();
    expect(bytes.toSet().length, bytes.length, reason: 'every catalogued opcode has a unique byte');
  });

  test('HeapPropertyToken catalog: unique (op,subop) keys, round-trip via lookup', () {
    final seen = <int>{};
    for (final t in HeapPropertyToken.values) {
      expect(seen.add((t.op << 8) | t.subop), isTrue, reason: 'duplicate (op,subop) for ${t.tokenName}');
      expect(HeapPropertyToken.lookup(t.op, t.subop), t);
      expect(t.tokenName, isNotEmpty);
    }
    expect(HeapPropertyToken.lookup(0xff, 0xff), isNull);
  });

  test('HeapRefKind maps raw tag ids to relationships', () {
    const kinds = <(int, HeapRefKind)>[
      (0x019, HeapRefKind.childRef),
      (0x04f, HeapRefKind.dcoRef),
      (0x01f, HeapRefKind.ownerRef),
      (0x050, HeapRefKind.dcoAggRef),
      (0x053, HeapRefKind.ddoRef),
      (0x113, HeapRefKind.srcDCORef),
      (0x28a, HeapRefKind.attachmentRef),
      (0x034, HeapRefKind.objectRef),
    ];
    for (final (raw, kind) in kinds) {
      expect(HeapRefKind.fromRaw(raw), kind, reason: '0x${raw.toRadixString(16)}');
    }
  });

  test('HeapAttribute catalog: unique 10-bit raw ids, fromRaw round-trip, concrete kinds', () {
    final seen = <int>{};
    for (final a in HeapAttribute.values) {
      if (a == HeapAttribute.unknown) continue;
      expect(seen.add(a.raw), isTrue, reason: 'duplicate raw 0x${a.raw.toRadixString(16)} on $a');
      expect(a.raw, inInclusiveRange(0, 0x3ff), reason: 'raw tag ids are 10-bit');
      expect(HeapAttribute.fromRaw(a.raw), a);
      expect(a.attrName, isNotEmpty);
      expect(a.kind, isNot(HeapAttrKind.unknown));
    }
    expect(HeapAttribute.fromRaw(0x399), HeapAttribute.unknown);
    expect(HeapAttribute.unknown.raw, -1);
  });
}
