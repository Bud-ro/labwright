import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:test/test.dart';

import 'test_util.dart';

String _shown(HeapSpanValue? value) => switch (value) {
  null => 'none',
  HeapRectValue(:final rect) => 'rect ${rect.top} ${rect.left} ${rect.bottom} ${rect.right}',
  HeapTextValue(:final text) => 'text $text',
  HeapColorValue(:final rgb) => 'color ${rgb?.toRadixString(16)}',
  HeapNumberValue(:final value, :final ascii) => 'number $value${ascii == null ? '' : ' $ascii'}',
  HeapDoubleValue(:final value) => 'double $value',
};

void main() {
  test('a heap parsed with spans reads as one named row per record', () {
    final body = heapBody([
      ...open(BdObjectClass.constant.code, 5),
      ...hx('10 e1 01 fb 0007'),
      ...hx('10 77 00 fb'),
      ...hx('08 77'),
      ...childRef(9),
      ...bounds(-2, -1, 10, 20),
      ...caption('Knob'),
      ...hx('c4 44 00'),
      ...hx('c4 99 01 00'),
      ...hx('84 28 ff 12 34 56'),
      ...hx('84 28 01 00 00 00'),
      ...hx('c5 f5 08 bff0000000000000'),
      ...hx('84 f5 00 00 00 07'),
      ...hx('c5 29 08 0008 0000 0010 0008'),
      ...c6blob(0x6c, 'Robot!'),
      ...hx('c5 e7 02 04 10'),
      ...hx('44 c4 56 49'),
      ...hx('02 fe 00 00 00 00 00'),
      ...close(),
      0x99,
    ]);
    final spans = HeapSpans.ofBody('BDHb', body)!;
    expect(
      [for (final span in spans.all) '${span.kind.name} | ${span.title} | ${span.detail} | ${_shown(span.value)}'],
      [
        'objectOpen | Object · Constant | Declares object #5 of class 0x13. | number 5',
        'property | 10 e1 · controlStyleCount | Object property. | number 7',
        'groupOpen | Group open · tag 0x77 | Opens a bracket-tree group; the type tag at +3 distinguishes it from '
            'a property token. Its close carries lead 0x08 and the same tag. | none',
        'groupClose | Group close · tag 0x77 | Closes the group opened with lead 0x10 and the same tag. | none',
        'reference | childRef → #9 | A typed reference to another object. | number 9',
        'record | C4 2d · bounds | Rectangle (4× s16). | rect -2 -1 10 20',
        'record | C4 22 · caption | String payload. | text Knob',
        'record | C4 44 · container44 | A framed record with a 0-byte payload. | none',
        'record | C4 99 · record | A framed record with a 1-byte payload. | none',
        'attribute | 84 · backgroundColor | Colour. | color 123456',
        'attribute | 84 · backgroundColor | Colour. | color null',
        'attribute | c5 · scaleDMin | Numeric-control parameter (f64). | double -1.0',
        'attribute | 84 · attribute 0xf5 | unknown attribute (u32). | number 7',
        'attribute | c5 · termBounds | Rectangle (4× s16). | rect 8 0 16 8',
        'attribute | c6 · constValue | String/blob. | text Robot!',
        'attribute | c5 · compressedWireTable | A length-prefixed container whose lead byte counts its entries. | '
            'number 4',
        'attribute | 44 · nodeName | text attribute (u16). | number 22089 VI',
        'other | lead 0x2 | A framed record of no decoded family. | none',
        'groupClose | Group close · tag 0x19 | Closes the group opened with lead 0x10 and the same tag. | none',
      ],
    );
    expect(spans.framedEnd, body.length - 1);
    expect(spans[1].confidence, 'inferred');
    expect(spans[4].confidence, isNull);
    expect([spans[0].objectRow, spans[5].objectRow, spans[18].objectRow], [0, 0, 0]);
    expect(spans[spans.indexAt(spans[6].offset)].title, spans[6].title);
    expect(spans.indexAt(body.length), spans.length);
    expect(spans[7].tier, HeapDecodeTier.valueKindKnown);
    spans.dispose();
  });

  test('a body too short to hold a record has no spans', () {
    expect(HeapSpans.ofBody('BDHb', hx('00000001 08')), isNull);
    expect(HeapSpans.ofBody('VCTP', heapBody(close())), isNull);
  });

  test('the spans of a section of a parsed document are found without parsing it twice', () {
    final section = ViSection.loose(
      'FPHb',
      heapBody([...open(FpObjectClass.numeric.code, 1), ...close()]),
      spans: true,
    );
    final spans = HeapSpans.of(section)!;
    expect(spans.tables, same(section.doc.tables));
    expect(spans[0].title, startsWith('Object · '));
    final plain = ViSection.loose('FPHb', heapBody([...open(FpObjectClass.numeric.code, 1), ...close()]));
    final framed = HeapSpans.of(plain)!;
    expect(framed.tables, isNot(same(plain.doc.tables)));
    expect([for (final span in framed.all) span.kind], [HeapSpanKind.objectOpen, HeapSpanKind.groupClose]);
    framed.dispose();
    expect(plain.doc.isDisposed, isFalse);
  });
}
