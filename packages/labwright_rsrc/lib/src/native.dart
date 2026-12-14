@DefaultAsset('package:labwright_rsrc/labwright_rsrc')
library;

import 'dart:ffi';

final class LwDocHandle extends Opaque {}

final class LwEditHandle extends Opaque {}

final class LwSpanStruct extends Struct {
  @Uint32()
  external int at;
  @Uint32()
  external int len;
}

final class LwRefusalStruct extends Struct {
  @Uint16()
  external int table;
  @Uint16()
  external int fieldIndex;
  @Uint32()
  external int row;
  @Uint16()
  external int rule;
  @Uint16()
  external int reserved;
}

final class LwCaseStruct extends Struct {
  @Uint32()
  external int value;
  @Uint32()
  external int mask;
  @Uint8()
  external int type;
  @Uint8()
  external int reserved;
  @Uint16()
  external int refers;
}

final class LwFieldStruct extends Struct {
  external Pointer<Char> name;
  external Pointer<Char> doc;
  @Uint16()
  external int offset;
  @Uint16()
  external int size;
  @Uint8()
  external int type;
  @Uint8()
  external int isKey;
  @Uint16()
  external int refers;
  external Pointer<Char> values;
  @Uint16()
  external int flags;
  @Uint16()
  external int caseCount;
  external Pointer<Char> selector;
  external Pointer<LwCaseStruct> cases;
}

final class LwTableInfoStruct extends Struct {
  external Pointer<Char> table;
  external Pointer<Char> name;
  external Pointer<Char> doc;
  external Pointer<LwFieldStruct> fields;
  @Uint16()
  external int fieldCount;
  @Uint16()
  external int rowSize;
  @Uint8()
  external int layer;
  @Uint8()
  external int placedFields;
}

@Native<Int32 Function(Pointer<Uint8>, Size, Pointer<Pointer<LwDocHandle>>)>(symbol: 'lw_parse')
external int lwParse(Pointer<Uint8> bytes, int len, Pointer<Pointer<LwDocHandle>> doc);

@Native<Pointer<Void> Function(Pointer<LwDocHandle>, Uint16, Pointer<Uint32>)>(symbol: 'lw_rows')
external Pointer<Void> lwRows(Pointer<LwDocHandle> doc, int table, Pointer<Uint32> count);

@Native<Pointer<Uint8> Function(Pointer<LwDocHandle>, Pointer<Size>)>(symbol: 'lw_pool', isLeaf: true)
external Pointer<Uint8> lwPool(Pointer<LwDocHandle> doc, Pointer<Size> len);

@Native<Uint32 Function(Pointer<LwDocHandle>, Uint16, Uint64)>(symbol: 'lw_find')
external int lwFind(Pointer<LwDocHandle> doc, int table, int key);

@Native<Int32 Function(Pointer<LwDocHandle>, Uint32, Pointer<Pointer<LwDocHandle>>)>(symbol: 'lw_open')
external int lwOpen(Pointer<LwDocHandle> doc, int section, Pointer<Pointer<LwDocHandle>> inner);

@Native<Void Function(Pointer<LwDocHandle>)>(symbol: 'lw_retain', isLeaf: true)
external void lwRetain(Pointer<LwDocHandle> doc);

@Native<Void Function(Pointer<LwDocHandle>)>(symbol: 'lw_release')
external void lwRelease(Pointer<LwDocHandle> doc);

@Native<Int32 Function(Pointer<LwDocHandle>, Int32, Pointer<Uint8>, Size, Pointer<Size>)>(symbol: 'lw_emit')
external int lwEmit(Pointer<LwDocHandle> doc, int form, Pointer<Uint8> out, int cap, Pointer<Size> len);

@Native<Int32 Function(Pointer<LwDocHandle>, Pointer<Pointer<LwEditHandle>>)>(symbol: 'lw_edit_begin')
external int lwEditBegin(Pointer<LwDocHandle> base, Pointer<Pointer<LwEditHandle>> edit);

@Native<Int32 Function(Pointer<LwEditHandle>, Pointer<Uint8>, Size, Pointer<LwSpanStruct>)>(symbol: 'lw_edit_bytes')
external int lwEditBytes(Pointer<LwEditHandle> edit, Pointer<Uint8> bytes, int len, Pointer<LwSpanStruct> at);

@Native<Int32 Function(Pointer<LwEditHandle>, Uint16, Pointer<Uint8>, Uint32)>(symbol: 'lw_edit_table', isLeaf: true)
external int lwEditTable(Pointer<LwEditHandle> edit, int table, Pointer<Uint8> rows, int count);

@Native<Int32 Function(Pointer<LwEditHandle>, Pointer<Pointer<LwDocHandle>>, Pointer<LwRefusalStruct>)>(
  symbol: 'lw_edit_commit',
)
external int lwEditCommit(
  Pointer<LwEditHandle> edit,
  Pointer<Pointer<LwDocHandle>> doc,
  Pointer<LwRefusalStruct> refusal,
);

@Native<Void Function(Pointer<LwEditHandle>)>(symbol: 'lw_edit_abort')
external void lwEditAbort(Pointer<LwEditHandle> edit);

@Native<Pointer<LwTableInfoStruct> Function(Uint16)>(symbol: 'lw_describe', isLeaf: true)
external Pointer<LwTableInfoStruct> lwDescribe(int table);

@Native<Uint16 Function()>(symbol: 'lw_table_count', isLeaf: true)
external int lwTableCount();
