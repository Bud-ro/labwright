import 'dart:math' as math;
import 'dart:typed_data';

import '../generated/doc_tables.dart';

const int _firstRows = 64;

abstract class Rows {
  int length = 0;
  int _capacity = 0;

  @pragma('vm:prefer-inline')
  int add() {
    if (length == _capacity) {
      _capacity = math.max(_firstRows, _capacity * 2);
      resize(_capacity);
    }
    return length++;
  }

  void resize(int capacity);

  void truncate(int to) {
    clear(to, length);
    length = to;
  }

  void clear(int from, int to) {}
}

Uint8List _u8(Uint8List l, int n) => Uint8List(n)..setRange(0, l.length, l);
Uint16List _u16(Uint16List l, int n) => Uint16List(n)..setRange(0, l.length, l);
Int16List _i16(Int16List l, int n) => Int16List(n)..setRange(0, l.length, l);
Uint32List _u32(Uint32List l, int n) => Uint32List(n)..setRange(0, l.length, l);
Int32List _i32(Int32List l, int n) => Int32List(n)..setRange(0, l.length, l);
Float64List _f64(Float64List l, int n) => Float64List(n)..setRange(0, l.length, l);
Uint8List _v8(Uint8List l, int n) => Uint8List.sublistView(l, 0, n);
Uint16List _v16(Uint16List l, int n) => Uint16List.sublistView(l, 0, n);
Int16List _vi16(Int16List l, int n) => Int16List.sublistView(l, 0, n);
Uint32List _v32(Uint32List l, int n) => Uint32List.sublistView(l, 0, n);
Int32List _vi32(Int32List l, int n) => Int32List.sublistView(l, 0, n);
Float64List _vf64(Float64List l, int n) => Float64List.sublistView(l, 0, n);

final class Bytes {
  Uint8List data = Uint8List(_firstRows);
  int length = 0;

  void reserve(int n) {
    if (length + n <= data.length) return;
    data = _u8(data, math.max(length + n, data.length * 2));
  }

  @pragma('vm:prefer-inline')
  void addByte(int byte) {
    if (length == data.length) reserve(1);
    data[length++] = byte;
  }

  int addRange(Uint8List source, int from, int to) {
    final at = length;
    reserve(to - from);
    data.setRange(length, length + to - from, source, from);
    length += to - from;
    return at;
  }

  Uint8List view() => _v8(data, length);
}

final class ObjectRows extends Rows {
  Uint8List present = Uint8List(0), typeEvidence = Uint8List(0);
  Uint32List oid = Uint32List(0), termCount = Uint32List(0), objFlags = Uint32List(0), typeDescIdx = Uint32List(0);
  Uint32List refsEnd = Uint32List(0);
  Uint16List classCode = Uint16List(0);
  Int16List termBoundsTop = Int16List(0), termBoundsLeft = Int16List(0);
  Int16List termBoundsBottom = Int16List(0), termBoundsRight = Int16List(0);
  Int32List parent = Int32List(0), payload = Int32List(0), bounds = Int32List(0), color = Int32List(0);
  Int32List detail = Int32List(0), originTop = Int32List(0), originLeft = Int32List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    typeEvidence = _u8(typeEvidence, n);
    oid = _u32(oid, n);
    termCount = _u32(termCount, n);
    objFlags = _u32(objFlags, n);
    typeDescIdx = _u32(typeDescIdx, n);
    refsEnd = _u32(refsEnd, n);
    classCode = _u16(classCode, n);
    termBoundsTop = _i16(termBoundsTop, n);
    termBoundsLeft = _i16(termBoundsLeft, n);
    termBoundsBottom = _i16(termBoundsBottom, n);
    termBoundsRight = _i16(termBoundsRight, n);
    parent = _i32(parent, n);
    payload = _i32(payload, n);
    bounds = _i32(bounds, n);
    color = _i32(color, n);
    detail = _i32(detail, n);
    originTop = _i32(originTop, n);
    originLeft = _i32(originLeft, n);
  }

  ObjectTable table() {
    final n = length;
    return ObjectTable.of(
      n,
      _v8(present, n),
      _v32(oid, n),
      _v16(classCode, n),
      _vi32(parent, n),
      Uint32List(n),
      Uint32List(n),
      _v8(typeEvidence, n),
      _v32(termCount, n),
      _v32(objFlags, n),
      _v32(typeDescIdx, n),
      _vi16(termBoundsTop, n),
      _vi16(termBoundsLeft, n),
      _vi16(termBoundsBottom, n),
      _vi16(termBoundsRight, n),
      _v32(refsEnd, n),
      _vi32(payload, n),
      _vi32(bounds, n),
      _vi32(color, n),
      _vi32(detail, n),
    )..detached = true;
  }
}

final class BoundsRows extends Rows {
  Int16List top = Int16List(0), left = Int16List(0), bottom = Int16List(0), right = Int16List(0);
  Int32List absTop = Int32List(0), absLeft = Int32List(0), absBottom = Int32List(0), absRight = Int32List(0);

  @override
  void resize(int n) {
    top = _i16(top, n);
    left = _i16(left, n);
    bottom = _i16(bottom, n);
    right = _i16(right, n);
    absTop = _i32(absTop, n);
    absLeft = _i32(absLeft, n);
    absBottom = _i32(absBottom, n);
    absRight = _i32(absRight, n);
  }

  ObjectBoundsTable table() {
    final n = length;
    return ObjectBoundsTable.of(
      n,
      _vi16(top, n),
      _vi16(left, n),
      _vi16(bottom, n),
      _vi16(right, n),
      _vi32(absTop, n),
      _vi32(absLeft, n),
      _vi32(absBottom, n),
      _vi32(absRight, n),
      Uint32List(n),
    )..detached = true;
  }
}

final class ColorRows extends Rows {
  Uint8List present = Uint8List(0);
  Uint32List bg = Uint32List(0), fg = Uint32List(0), content = Uint32List(0), chrome = Uint32List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    bg = _u32(bg, n);
    fg = _u32(fg, n);
    content = _u32(content, n);
    chrome = _u32(chrome, n);
  }

  ObjectColorTable table() {
    final n = length;
    return ObjectColorTable.of(n, _v8(present, n), _v32(bg, n), _v32(fg, n), _v32(content, n), _v32(chrome, n))
      ..detached = true;
  }
}

final class DetailRows extends Rows {
  Uint8List present = Uint8List(0);
  Uint32List labelLength = Uint32List(0), labelAt = Uint32List(0), labelLen = Uint32List(0);
  Uint32List helpTextAt = Uint32List(0), helpTextLen = Uint32List(0);
  Uint32List displayFormatAt = Uint32List(0), displayFormatLen = Uint32List(0);
  Uint32List labelModeWord = Uint32List(0), arrayIndex = Uint32List(0);
  Uint32List textRunsFirst = Uint32List(0), textRunsCount = Uint32List(0);
  Uint32List itemsFirst = Uint32List(0), itemsCount = Uint32List(0), termBmp = Uint32List(0), conNum = Uint32List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    labelLength = _u32(labelLength, n);
    labelAt = _u32(labelAt, n);
    labelLen = _u32(labelLen, n);
    helpTextAt = _u32(helpTextAt, n);
    helpTextLen = _u32(helpTextLen, n);
    displayFormatAt = _u32(displayFormatAt, n);
    displayFormatLen = _u32(displayFormatLen, n);
    labelModeWord = _u32(labelModeWord, n);
    arrayIndex = _u32(arrayIndex, n);
    textRunsFirst = _u32(textRunsFirst, n);
    textRunsCount = _u32(textRunsCount, n);
    itemsFirst = _u32(itemsFirst, n);
    itemsCount = _u32(itemsCount, n);
    termBmp = _u32(termBmp, n);
    conNum = _u32(conNum, n);
  }

  ObjectDetailTable table() {
    final n = length;
    return ObjectDetailTable.of(
      n,
      _v8(present, n),
      Uint32List(n),
      _v32(labelLength, n),
      _v32(labelAt, n),
      _v32(labelLen, n),
      _v32(helpTextAt, n),
      _v32(helpTextLen, n),
      _v32(displayFormatAt, n),
      _v32(displayFormatLen, n),
      _v32(labelModeWord, n),
      _v32(arrayIndex, n),
      _v32(textRunsFirst, n),
      _v32(textRunsCount, n),
      _v32(itemsFirst, n),
      _v32(itemsCount, n),
      _v32(termBmp, n),
      _v32(conNum, n),
    )..detached = true;
  }
}

final class RefRows extends Rows {
  Uint32List owner = Uint32List(0), target = Uint32List(0);
  Uint16List kind = Uint16List(0);

  @override
  void resize(int n) {
    owner = _u32(owner, n);
    target = _u32(target, n);
    kind = _u16(kind, n);
  }

  RefTable grouped(Uint32List ends) {
    final n = length;
    var at = 0;
    for (var i = 0; i < ends.length; i++) {
      final count = ends[i];
      ends[i] = at;
      at += count;
    }
    final byOwner = Uint32List(n), kinds = Uint16List(n), targets = Uint32List(n);
    for (var i = 0; i < n; i++) {
      final row = owner[i], slot = ends[row]++;
      byOwner[slot] = row;
      kinds[slot] = kind[i];
      targets[slot] = target[i];
    }
    return RefTable.of(n, byOwner, kinds, targets)..detached = true;
  }
}

final class PairRows extends Rows {
  Uint32List first = Uint32List(0), second = Uint32List(0);

  @override
  void resize(int n) {
    first = _u32(first, n);
    second = _u32(second, n);
  }

  @override
  void clear(int from, int to) {
    first.fillRange(from, to, 0);
    second.fillRange(from, to, 0);
  }

  TextRunTable textRuns() => TextRunTable.of(length, _v32(first, length), _v32(second, length))..detached = true;

  ItemTable items() => ItemTable.of(length, _v32(first, length), _v32(second, length))..detached = true;

  SelectorStringTable selectorStrings() =>
      SelectorStringTable.of(length, _v32(first, length), _v32(second, length))..detached = true;
}

final class RangeRows extends Rows {
  Int32List low = Int32List(0), high = Int32List(0);
  Uint32List lowBound = Uint32List(0), highBound = Uint32List(0), frame = Uint32List(0);

  @override
  void resize(int n) {
    low = _i32(low, n);
    high = _i32(high, n);
    lowBound = _u32(lowBound, n);
    highBound = _u32(highBound, n);
    frame = _u32(frame, n);
  }

  @override
  void clear(int from, int to) {
    low.fillRange(from, to, 0);
    high.fillRange(from, to, 0);
    lowBound.fillRange(from, to, 0);
    highBound.fillRange(from, to, 0);
    frame.fillRange(from, to, 0);
  }

  SelectorRangeTable table() {
    final n = length;
    return SelectorRangeTable.of(
      n,
      _vi32(low, n),
      _vi32(high, n),
      _v32(lowBound, n),
      _v32(highBound, n),
      _v32(frame, n),
    )..detached = true;
  }
}

final class OwnedRows extends Rows {
  Uint32List owner = Uint32List(0), first = Uint32List(0), second = Uint32List(0);

  @override
  void resize(int n) {
    owner = _u32(owner, n);
    first = _u32(first, n);
    second = _u32(second, n);
  }

  ({Uint32List owner, Uint32List first, Uint32List second}) grouped(Uint32List firsts, Uint32List counts) {
    var at = 0;
    for (var i = 0; i < firsts.length; i++) {
      firsts[i] = at;
      at += counts[i];
    }
    final n = length, owners = Uint32List(n), a = Uint32List(n), b = Uint32List(n);
    for (var i = 0; i < n; i++) {
      final row = owner[i], slot = firsts[row]++;
      owners[slot] = row;
      a[slot] = first[i];
      b[slot] = second[i];
    }
    for (var i = 0; i < firsts.length; i++) {
      firsts[i] -= counts[i];
    }
    return (owner: owners, first: a, second: b);
  }
}

final class ConstantRows extends Rows {
  Uint8List present = Uint8List(0), scalar = Uint8List(0);
  Uint32List rawAt = Uint32List(0), rawLen = Uint32List(0), textAt = Uint32List(0), textLen = Uint32List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    scalar = _u8(scalar, n);
    rawAt = _u32(rawAt, n);
    rawLen = _u32(rawLen, n);
    textAt = _u32(textAt, n);
    textLen = _u32(textLen, n);
  }

  BdConstantTable table() {
    final n = length;
    return BdConstantTable.of(
      n,
      _v8(present, n),
      _v32(rawAt, n),
      _v32(rawLen, n),
      _v8(scalar, n),
      _v32(textAt, n),
      _v32(textLen, n),
    )..detached = true;
  }
}

final class FramesRows extends Rows {
  Uint8List present = Uint8List(0);
  Uint32List dIdx = Uint32List(0), defaultFrame = Uint32List(0);
  Uint32List rangesFirst = Uint32List(0), rangesCount = Uint32List(0);
  Uint32List stringsFirst = Uint32List(0), stringsCount = Uint32List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    dIdx = _u32(dIdx, n);
    defaultFrame = _u32(defaultFrame, n);
    rangesFirst = _u32(rangesFirst, n);
    rangesCount = _u32(rangesCount, n);
    stringsFirst = _u32(stringsFirst, n);
    stringsCount = _u32(stringsCount, n);
  }

  BdFramesTable table() {
    final n = length;
    return BdFramesTable.of(
      n,
      _v8(present, n),
      _v32(dIdx, n),
      _v32(defaultFrame, n),
      _v32(rangesFirst, n),
      _v32(rangesCount, n),
      _v32(stringsFirst, n),
      _v32(stringsCount, n),
    )..detached = true;
  }
}

final class SignalRows extends Rows {
  Uint8List present = Uint8List(0);
  Uint32List wireTableAt = Uint32List(0), wireTableLen = Uint32List(0);
  Uint16List lastSignalKind = Uint16List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    wireTableAt = _u32(wireTableAt, n);
    wireTableLen = _u32(wireTableLen, n);
    lastSignalKind = _u16(lastSignalKind, n);
  }

  BdSignalTable table() {
    final n = length;
    return BdSignalTable.of(n, _v8(present, n), _v32(wireTableAt, n), _v32(wireTableLen, n), _v16(lastSignalKind, n))
      ..detached = true;
  }
}

final class PrimitiveRows extends Rows {
  Uint8List present = Uint8List(0);
  Uint16List primResId = Uint16List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    primResId = _u16(primResId, n);
  }

  BdPrimitiveTable table() =>
      BdPrimitiveTable.of(length, _v8(present, length), _v16(primResId, length))..detached = true;
}

final class ForeignCallRows extends Rows {
  Uint8List present = Uint8List(0);
  Uint32List pathAt = Uint32List(0), pathLen = Uint32List(0), entryAt = Uint32List(0), entryLen = Uint32List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    pathAt = _u32(pathAt, n);
    pathLen = _u32(pathLen, n);
    entryAt = _u32(entryAt, n);
    entryLen = _u32(entryLen, n);
  }

  BdForeignCallTable table() {
    final n = length;
    return BdForeignCallTable.of(
      n,
      _v8(present, n),
      _v32(pathAt, n),
      _v32(pathLen, n),
      _v32(entryAt, n),
      _v32(entryLen, n),
    )..detached = true;
  }
}

final class RangeValueRows extends Rows {
  Uint8List present = Uint8List(0);
  Float64List min = Float64List(0), max = Float64List(0);

  @override
  void resize(int n) {
    present = _u8(present, n);
    min = _f64(min, n);
    max = _f64(max, n);
  }

  FpNumericRangeTable table() =>
      FpNumericRangeTable.of(length, _v8(present, length), _vf64(min, length), _vf64(max, length))..detached = true;
}

final class GraphRows extends Rows {
  Uint32List namesCount = Uint32List(0), colorsCount = Uint32List(0);

  @override
  void resize(int n) {
    namesCount = _u32(namesCount, n);
    colorsCount = _u32(colorsCount, n);
  }
}

final class HeapRows extends Rows {
  Uint32List section = Uint32List(0), objectsFirst = Uint32List(0), objectsCount = Uint32List(0);
  Uint8List kind = Uint8List(0);

  @override
  void resize(int n) {
    section = _u32(section, n);
    objectsFirst = _u32(objectsFirst, n);
    objectsCount = _u32(objectsCount, n);
    kind = _u8(kind, n);
  }

  HeapTable table() {
    final n = length;
    return HeapTable.of(
      n,
      _v32(section, n),
      _v8(kind, n),
      _v32(objectsFirst, n),
      _v32(objectsCount, n),
      Uint32List(n),
      Uint32List(n),
      Uint32List(n),
      Uint32List(n),
      Uint32List(n),
    )..detached = true;
  }
}

final Expando<Uint8List> heapBlobs = Expando('the heap payload bytes the offsets of a table set name');
