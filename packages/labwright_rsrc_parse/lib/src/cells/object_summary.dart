@DefaultAsset('package:labwright_rsrc_parse/labwright_cells')
library;

import 'dart:ffi';
import 'dart:typed_data';

import '../generated/doc_tables.dart';

enum SummaryTable {
  object(20),
  bounds(8),
  color(5),
  detail(16),
  ref(3),
  textRun(2),
  item(2),
  selectorRange(5),
  selectorString(2),
  plotName(3),
  plotColor(3),
  constant(6),
  frames(7),
  signal(4),
  primitive(2),
  foreignCall(5),
  numericRange(3),
  graph(4),
  heap(4);

  const SummaryTable(this.columns);

  final int columns;

  static final int columnCount = values.fold(0, (sum, table) => sum + table.columns);
}

enum _Shape { tables, columns }

enum _Tail { strings, stringsLen, blobs, blobsLen }

enum HeapRefWord { root, section, kind }

@Native<Int32 Function(Pointer<Void>, Pointer<Uint32>, Size, Pointer<Uint64>)>(symbol: 'lwc_summarize', isLeaf: true)
external int _lwcSummarize(Pointer<Void> doc, Pointer<Uint32> heaps, int count, Pointer<Uint64> out);

@Native<Void Function(Pointer<Uint64>)>(symbol: 'lwc_summary_shape', isLeaf: true)
external void _lwcSummaryShape(Pointer<Uint64> out);

final bool _shapeAgrees = () {
  final shape = Uint64List(_Shape.values.length);
  _lwcSummaryShape(shape.address);
  return shape[_Shape.tables.index] == SummaryTable.values.length &&
      shape[_Shape.columns.index] == SummaryTable.columnCount;
}();

final Expando<Uint8List> heapBlobs = Expando('the heap payload bytes the offsets of a table set name');

final Uint32List _absent = Uint32List(0);

final Expando<bool> _corrected = Expando('tables whose absolute bounds carry the label, sequence and pane corrections');

bool boundsCorrected(DocTables tables) => _corrected[tables] ?? false;

final Expando<bool> _summarized = Expando('tables built from the object summary of a cell document');

bool fromCellSummary(DocTables tables) => _summarized[tables] ?? false;

final class _Columns {
  _Columns(this._words, this._rows);

  final Uint64List _words;
  final int _rows;
  int _next = SummaryTable.values.length;
  int length = 0;

  void table(SummaryTable table) => length = _words[table.index];

  int _take() => _words[_next++];

  Uint8List u8() {
    final at = _take();
    return length == 0 ? Uint8List(0) : Pointer<Uint8>.fromAddress(at).asTypedList(length);
  }

  Uint16List u16() {
    final at = _take();
    return length == 0 ? Uint16List(0) : Pointer<Uint16>.fromAddress(at).asTypedList(length);
  }

  Int16List i16() {
    final at = _take();
    return length == 0 ? Int16List(0) : Pointer<Int16>.fromAddress(at).asTypedList(length);
  }

  Uint32List u32() {
    final at = _take();
    return length == 0 ? Uint32List(0) : Pointer<Uint32>.fromAddress(at).asTypedList(length);
  }

  Int32List i32() {
    final at = _take();
    return length == 0 ? Int32List(0) : Pointer<Int32>.fromAddress(at).asTypedList(length);
  }

  Float64List f64() {
    final at = _take();
    return length == 0 ? Float64List(0) : Pointer<Double>.fromAddress(at).asTypedList(length);
  }

  void skip() => _next++;

  Uint8List tail(_Tail at, _Tail len) {
    final base = _rows + SummaryTable.columnCount;
    final n = _words[base + len.index];
    return n == 0 ? Uint8List(0) : Pointer<Uint8>.fromAddress(_words[base + at.index]).asTypedList(n);
  }
}

DocTables summaryTables(Pointer<Void> doc, Uint32List heaps, DocTables native) {
  if (!_shapeAgrees) throw StateError('the cell library and its Dart binding disagree on the object summary');
  final words = Uint64List(SummaryTable.values.length + SummaryTable.columnCount + _Tail.values.length);
  final status = _lwcSummarize(doc, heaps.address, heaps.length ~/ HeapRefWord.values.length, words.address);
  if (status != 0) throw StateError('the cell library could not summarize the heaps: status $status');
  final c = _Columns(words, SummaryTable.values.length);

  c.table(SummaryTable.object);
  final objects = c.length;
  final oid = c.u32(), classCode = c.u16(), parent = c.i32(), payload = c.i32(), bounds = c.i32(), color = c.i32();
  final detail = c.i32(), present = c.u8(), typeEvidence = c.u8(), termCount = c.u32(), objFlags = c.u32();
  final typeDescIdx = c.u32(), tbTop = c.i16(), tbLeft = c.i16(), tbBottom = c.i16(), tbRight = c.i16();
  final refsEnd = c.u32();
  c
    ..skip()
    ..skip()
    ..skip();
  final object = ObjectTable.of(
    objects,
    present,
    oid,
    classCode,
    parent,
    _absent,
    _absent,
    typeEvidence,
    termCount,
    objFlags,
    typeDescIdx,
    tbTop,
    tbLeft,
    tbBottom,
    tbRight,
    refsEnd,
    payload,
    bounds,
    color,
    detail,
  );

  c.table(SummaryTable.bounds);
  final objectBounds = ObjectBoundsTable.of(
    c.length,
    c.i16(),
    c.i16(),
    c.i16(),
    c.i16(),
    c.i32(),
    c.i32(),
    c.i32(),
    c.i32(),
    _absent,
  );

  c.table(SummaryTable.color);
  final objectColor = ObjectColorTable.of(c.length, c.u8(), c.u32(), c.u32(), c.u32(), c.u32());

  c.table(SummaryTable.detail);
  final detailPresent = c.u8();
  final objectDetail = ObjectDetailTable.of(
    c.length,
    detailPresent,
    _absent,
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
    c.u32(),
  );

  c.table(SummaryTable.ref);
  final ref = RefTable.of(c.length, c.u32(), c.u16(), c.u32());
  c.table(SummaryTable.textRun);
  final textRun = TextRunTable.of(c.length, c.u32(), c.u32());
  c.table(SummaryTable.item);
  final item = ItemTable.of(c.length, c.u32(), c.u32());
  c.table(SummaryTable.selectorRange);
  final selectorRange = SelectorRangeTable.of(c.length, c.i32(), c.i32(), c.u32(), c.u32(), c.u32());
  c.table(SummaryTable.selectorString);
  final selectorString = SelectorStringTable.of(c.length, c.u32(), c.u32());
  c.table(SummaryTable.plotName);
  final plotName = PlotNameTable.of(c.length, c.u32(), c.u32(), c.u32());
  c.table(SummaryTable.plotColor);
  final plotColor = PlotColorTable.of(c.length, c.u32(), c.u32());
  c.skip();
  c.table(SummaryTable.constant);
  final constantPresent = c.u8(), rawAt = c.u32(), rawLen = c.u32(), scalar = c.u8();
  final bdConstant = BdConstantTable.of(c.length, constantPresent, rawAt, rawLen, scalar, c.u32(), c.u32());
  c.table(SummaryTable.frames);
  final bdFrames = BdFramesTable.of(c.length, c.u8(), c.u32(), c.u32(), c.u32(), c.u32(), c.u32(), c.u32());
  c.table(SummaryTable.signal);
  final bdSignal = BdSignalTable.of(c.length, c.u8(), c.u32(), c.u32(), c.u16());
  c.table(SummaryTable.primitive);
  final bdPrimitive = BdPrimitiveTable.of(c.length, c.u8(), c.u16());
  c.table(SummaryTable.foreignCall);
  final bdForeignCall = BdForeignCallTable.of(c.length, c.u8(), c.u32(), c.u32(), c.u32(), c.u32());
  c.table(SummaryTable.numericRange);
  final fpNumericRange = FpNumericRangeTable.of(c.length, c.u8(), c.f64(), c.f64());
  c.table(SummaryTable.graph);
  final fpGraph = FpGraphTable.of(c.length, c.u32(), c.u32(), c.u32(), c.u32());
  c.table(SummaryTable.heap);
  final heapCount = c.length;
  final heap = HeapTable.of(
    heapCount,
    c.u32(),
    c.u8(),
    c.u32(),
    c.u32(),
    _absent,
    _absent,
    _absent,
    _absent,
    _absent,
  );

  final tables = DocTables(
    file: native.file,
    inflated: native.inflated,
    strings: c.tail(_Tail.strings, _Tail.stringsLen),
    spanStrings: native.spanStrings,
    container: native.container.fork(),
    block: native.block.fork(),
    section: native.section.fork(),
    heap: heap,
    span: native.span.fork(),
    spanText: native.spanText.fork(),
    object: object,
    objectBounds: objectBounds,
    objectColor: objectColor,
    objectDetail: objectDetail,
    ref: ref,
    textRun: textRun,
    item: item,
    selectorRange: selectorRange,
    selectorString: selectorString,
    plotName: plotName,
    plotColor: plotColor,
    bdConstant: bdConstant,
    bdFrames: bdFrames,
    bdSignal: bdSignal,
    bdPrimitive: bdPrimitive,
    bdForeignCall: bdForeignCall,
    fpNumericRange: fpNumericRange,
    fpGraph: fpGraph,
    typePool: native.typePool.fork(),
    type: native.type.fork(),
    typeWord: native.typeWord.fork(),
    typeText: native.typeText.fork(),
    typeMap: native.typeMap.fork(),
    typeMapEntry: native.typeMapEntry.fork(),
    typeHeap: native.typeHeap.fork(),
    dataSpace: native.dataSpace.fork(),
    dataSpaceSlot: native.dataSpaceSlot.fork(),
    blockDecode: native.blockDecode.fork(),
    blockItem: native.blockItem.fork(),
    linkInfo: native.linkInfo.fork(),
    linkEntry: native.linkEntry.fork(),
    instance: native.instance.fork(),
    compiledCode: native.compiledCode.fork(),
    codeSymbol: native.codeSymbol.fork(),
  );
  heapBlobs[tables] = c.tail(_Tail.blobs, _Tail.blobsLen);
  _corrected[tables] = true;
  _summarized[tables] = true;
  return tables;
}
