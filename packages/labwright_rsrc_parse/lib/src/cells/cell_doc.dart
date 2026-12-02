@DefaultAsset('package:labwright_rsrc_parse/labwright_cells')
library;

import 'dart:ffi';
import 'dart:typed_data';

import '../viparse.dart' show ViFormatException;

enum CellKind {
  opaque,
  text,
  integer,
  list,
  chunk,
  image,
  block,
  section,
  heap,
  nest,
  scalar,
  counted,
  ref,
  open,
  typed,
  item,
  array,
  rect,
  real,
  string,
  words,
  record,
  blob,
  constant,
  zeros,
  count,
  length,
  copy,
}

enum CellStatus { ok, outOfMemory, tooLarge, refused, malformed }

enum CellWord { be16, be32, u8, le16, le32 }

enum ImageChild {
  formatVersion,
  fileType,
  creator,
  reserved0,
  reserved1,
  reserved2,
  nameOrder,
  dataOrder,
  blocks,
  infoHeader,
  infoPad,
  trailer,
}

enum BlockChild { tag, sections }

enum SectionChild { id, word16, body, name }

enum _ViewWord { cellSlots, cellEnds, slotCounts, byteSlots, byteEnds }

const int cellShift = 12;
const int _byteShift = 16;
const int cellMask = (1 << cellShift) - 1;
const int _byteMask = (1 << _byteShift) - 1;
const int cellWords = 3;
const int _countBits = 32;
const int _wordMask = 0xffffffff;
const int _byteBits = 8;
const int _byteMaskValue = 0xff;
const int _tagShift = 16;

@Native<Int32 Function(Pointer<Uint8>, Size, Uint32, Pointer<Uint64>, Pointer<Uint32>)>(
  symbol: 'lwc_parse',
  isLeaf: true,
)
external int _lwcParse(Pointer<Uint8> file, int len, int depth, Pointer<Uint64> out, Pointer<Uint32> root);

@Native<Int32 Function(Pointer<Uint64>)>(symbol: 'lwc_new', isLeaf: true)
external int _lwcNew(Pointer<Uint64> out);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint8>, Size, Uint32, Uint32, Pointer<Uint32>)>(
  symbol: 'lwc_add_heap',
  isLeaf: true,
)
external int _lwcAddHeap(Pointer<Void> doc, Pointer<Uint8> body, int len, int section, int kind, Pointer<Uint32> root);

@Native<Void Function(Pointer<Void>, Pointer<Uint64>)>(symbol: 'lwc_view', isLeaf: true)
external void _lwcView(Pointer<Void> doc, Pointer<Uint64> out);

@Native<Void Function(Pointer<Void>)>(symbol: 'lwc_free', isLeaf: true)
external void _lwcFree(Pointer<Void> doc);

final NativeFinalizer _finalizer = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(_lwcFree).cast(),
);

Never _fail(int status) {
  final failure = CellStatus.values[status];
  if (failure == CellStatus.outOfMemory) throw const OutOfMemoryError();
  throw ViFormatException('the cell parser refused the input: ${failure.name}');
}

final class CellDoc implements Finalizable {
  CellDoc._(Pointer<Void> doc) : _doc = doc {
    _finalizer.attach(this, doc, detach: this);
  }

  factory CellDoc.parse(Uint8List file, {int depth = 0}) {
    final out = Uint64List(1), root = Uint32List(1);
    final status = _lwcParse(file.address, file.length, depth, out.address, root.address);
    if (status != CellStatus.ok.index) _fail(status);
    return CellDoc._(Pointer<Void>.fromAddress(out[0]))..root = root[0];
  }

  factory CellDoc.adopt(Pointer<Void> doc) => CellDoc._(doc);

  factory CellDoc.empty() {
    final out = Uint64List(1);
    final status = _lwcNew(out.address);
    if (status != CellStatus.ok.index) _fail(status);
    return CellDoc._(Pointer<Void>.fromAddress(out[0]));
  }

  Pointer<Void>? _doc;
  Pointer<Void> get pointer => _doc!;
  int root = 0;
  final Uint32List _out = Uint32List(1);
  CellSlots cellSlots = CellSlots(Int64List(0));
  List<Uint8List> byteSlots = [];

  int addHeap(Uint8List body, int section, int kind) {
    final status = _lwcAddHeap(_doc!, body.address, body.length, section, kind, _out.address);
    if (status != CellStatus.ok.index) _fail(status);
    return _out[0];
  }

  void bind() {
    final view = Uint64List(_ViewWord.values.length);
    _lwcView(_doc!, view.address);
    final counts = view[_ViewWord.slotCounts.index];
    final cellCount = counts & _wordMask, byteCount = counts >> _countBits;
    final cellPointers = Pointer<Pointer<Uint32>>.fromAddress(view[_ViewWord.cellSlots.index]);
    final known = cellSlots.addresses;
    if (cellCount != known.length) {
      final grown = Int64List(cellCount)..setRange(0, known.length, known);
      for (var k = known.length; k < cellCount; k++) {
        grown[k] = cellPointers[k].address;
      }
      cellSlots = CellSlots(grown);
    }
    final bytePointers = Pointer<Pointer<Uint8>>.fromAddress(view[_ViewWord.byteSlots.index]);
    final byteEnds = Pointer<Uint32>.fromAddress(view[_ViewWord.byteEnds.index]);
    for (var k = byteSlots.length; k < byteCount; k++) {
      byteSlots.add(bytePointers[k].asTypedList(byteEnds[k] - (k << _byteShift)));
    }
  }

  void dispose() {
    final doc = _doc;
    if (doc == null) return;
    _doc = null;
    cellSlots = CellSlots(Int64List(0));
    byteSlots = [];
    _finalizer.detach(this);
    _lwcFree(doc);
  }
}

extension type const CellSlots(Int64List addresses) {
  @pragma('vm:prefer-inline')
  Pointer<Uint32> operator [](int slot) => Pointer<Uint32>.fromAddress(addresses[slot]);
}

@pragma('vm:prefer-inline')
int cellKindOf(int word0) => word0 & _byteMaskValue;

@pragma('vm:prefer-inline')
int cellLeadOf(int word0) => (word0 >> _byteBits) & _byteMaskValue;

@pragma('vm:prefer-inline')
int cellTagOf(int word0) => word0 >> _tagShift;

@pragma('vm:prefer-inline')
Uint8List byteSlotOf(List<Uint8List> slots, int at) => slots[at >> _byteShift];

@pragma('vm:prefer-inline')
int byteOffsetOf(int at) => at & _byteMask;
