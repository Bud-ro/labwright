library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'src/native.dart';

part 'src/tables.g.dart';

const int lwNone = 0xffffffff;
const int lwNoTable = 0xffff;
const int lwNoField = 0xffff;
const int _wordBits = 32;
const int _wordMask = 0xffffffff;
const int _fourccBytes = 4;
const int _byteBits = 8;
const int _byteMask = 0xff;
const int _dimensionBytes = 4;
const Map<int, int> _numberSizes = {
  LwTypeCodes.i8: 1, LwTypeCodes.u8: 1, LwTypeCodes.enumU8: 1, //
  LwTypeCodes.i16: 2, LwTypeCodes.u16: 2, LwTypeCodes.enumU16: 2, //
  LwTypeCodes.i32: 4, LwTypeCodes.u32: 4, LwTypeCodes.enumU32: 4, LwTypeCodes.sgl: 4, //
  LwTypeCodes.i64: 8, LwTypeCodes.u64: 8, LwTypeCodes.dbl: 8,
};

extension type const LwSpan(int bits) {
  const LwSpan.of(int at, int len) : bits = at << _wordBits | len;
  int get at => bits >>> _wordBits;
  int get len => bits & _wordMask;
  bool get isEmpty => len == 0;
}

String fourccText(int fourcc) =>
    String.fromCharCodes([for (var i = _fourccBytes - 1; i >= 0; i--) fourcc >>> (i * _byteBits) & _byteMask]);

int fourccOf(String text) {
  if (text.length != _fourccBytes) throw ArgumentError.value(text, 'text', 'not four characters');
  return text.codeUnits.fold(0, (word, unit) => word << _byteBits | unit & _byteMask);
}

final class RsrcException implements Exception {
  const RsrcException(this.status, this.operation);
  final LwStatus status;
  final String operation;
  @override
  String toString() => 'RsrcException: $operation returned ${status.name}';
}

final class LwRefusal {
  const LwRefusal(this.table, this.field, this.row, this.rule);
  final LwTable? table;
  final int field;
  final int row;
  final LwRule rule;
  @override
  String toString() => 'LwRefusal(${table?.name}, field $field, row $row, ${rule.name})';
}

sealed class LwCommit {
  const LwCommit();
}

final class LwCommitted extends LwCommit {
  const LwCommitted(this.document);
  final RsrcDocument document;
}

final class LwRefused extends LwCommit {
  const LwRefused(this.refusal);
  final LwRefusal refusal;
}

final class LwSharedDocument {
  const LwSharedDocument._(this.address);
  final int address;
}

abstract base class LwRows implements Finalizable {
  LwRows(this.document, this.rowBytes, this.length, this._address);
  final RsrcDocument? document;
  final Uint8List rowBytes;
  final int length;
  final int _address;
  LwTable get tableId;
  List<String> get fieldNames;
  Object? field(int i, int f);
}

typedef _Rows = ({Uint8List bytes, int address});

final _scratch = malloc<Uint64>();
final _out = malloc<Pointer<Void>>();
final _refusal = malloc<LwRefusalStruct>();
final _span = malloc<LwSpanStruct>();
final _releaser = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<LwDocHandle>)>>(lwRelease).cast(),
);
final _emptyRows = Uint8List(0);
final Uint8List _cataloguePool = () {
  final pool = lwPool(nullptr, _scratch.cast());
  final len = _scratch.value;
  return pool == nullptr || len == 0 ? _emptyRows : pool.asTypedList(len);
}();

String _catalogueText(int at, int len) => utf8.decode(Uint8List.sublistView(_cataloguePool, at, at + len));
final String? _layoutMismatch = () {
  final count = lwTableCount();
  if (count != LwTable.values.length) {
    return 'the native library has $count tables, this binding ${LwTable.values.length}';
  }
  for (final table in LwTable.values) {
    final size = lwDescribe(table.index).ref.rowSize;
    if (size != table.rowSize) {
      return 'the native library lays out a ${table.name} row in $size bytes, this binding in ${table.rowSize}';
    }
  }
  return null;
}();

_Rows _rowsOf(Pointer<LwDocHandle> doc, LwTable table, int rowSize) {
  if (_layoutMismatch case final mismatch?) throw StateError(mismatch);
  final count = _scratch.cast<Uint32>();
  final rows = lwRows(doc, table.index, count);
  final n = count.value;
  return rows == nullptr || n == 0
      ? (bytes: _emptyRows, address: 0)
      : (bytes: rows.cast<Uint8>().asTypedList(n * rowSize), address: rows.address);
}

_Rows _builderRows(int byteCount) {
  if (byteCount == 0) return (bytes: _emptyRows, address: 0);
  final rows = calloc<Uint8>(byteCount);
  return (bytes: rows.asTypedList(byteCount, finalizer: calloc.nativeFree), address: rows.address);
}

LwStatus _status(int raw) => LwStatus.of(raw);

void _check(int raw, String operation) {
  if (raw != LwStatus.ok.value) throw RsrcException(_status(raw), operation);
}

final class LwFieldInfo {
  const LwFieldInfo._(this.name, this.doc, this.offset, this.size, this.type, this.isKey, this.refers, this.values);
  final String name;
  final String doc;
  final int offset;
  final int size;
  final LwFieldType type;
  final bool isKey;
  final LwTable? refers;
  final String? values;
}

final class LwTableInfo {
  const LwTableInfo._(this.table, this.name, this.rowType, this.doc, this.rowSize, this.layer, this.fields);
  final LwTable table;
  final String name;
  final String rowType;
  final String doc;
  final int rowSize;
  final LwLayer layer;
  final List<LwFieldInfo> fields;
}

final List<LwTableInfo> _tableInfos = List.unmodifiable([for (final table in LwTable.values) _describe(table)]);

LwTableInfo lwDescribeTable(LwTable table) => _tableInfos[table.index];

String? _cstrOrNull(Pointer<Char> text) => text == nullptr ? null : text.cast<Utf8>().toDartString();

LwTableInfo _describe(LwTable table) {
  final info = lwDescribe(table.index).ref;
  return LwTableInfo._(
    table,
    info.table.cast<Utf8>().toDartString(),
    info.name.cast<Utf8>().toDartString(),
    info.doc.cast<Utf8>().toDartString(),
    info.rowSize,
    LwLayer.of(info.layer),
    [
      for (var f = 0; f < info.fieldCount; f++)
        if ((info.fields + f).ref case final field)
          LwFieldInfo._(
            field.name.cast<Utf8>().toDartString(),
            field.doc.cast<Utf8>().toDartString(),
            field.offset,
            field.size,
            LwFieldType.of(field.type),
            field.isKey != 0,
            field.refers < LwTable.values.length ? LwTable.values[field.refers] : null,
            _cstrOrNull(field.values),
          ),
    ],
  );
}

final class RsrcDocument with _LwDocumentTables implements Finalizable {
  RsrcDocument._(this._doc) {
    _releaser.attach(this, _doc.cast(), detach: this);
    final pool = lwPool(_doc, _scratch.cast());
    final len = _scratch.value;
    _pool = pool == nullptr || len == 0 ? _emptyRows : pool.asTypedList(len);
  }

  factory RsrcDocument.parse(Uint8List bytes) {
    final input = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    try {
      input.asTypedList(bytes.length).setAll(0, bytes);
      _check(lwParse(input, bytes.length, _out.cast()), 'lw_parse');
      return RsrcDocument._(_out.value.cast());
    } finally {
      malloc.free(input);
    }
  }

  factory RsrcDocument.receive(LwSharedDocument shared) =>
      RsrcDocument._(Pointer<LwDocHandle>.fromAddress(shared.address));

  Pointer<LwDocHandle> _doc;
  late Uint8List _pool;
  final List<LwRows?> _views = List.filled(LwTable.values.length, null);

  Uint8List get pool => _pool;

  @override
  T _view<T extends LwRows>(LwTable table, int rowSize, T Function(RsrcDocument, _Rows) make) =>
      (_views[table.index] ??= make(this, _rowsOf(_live, table, rowSize))) as T;

  Pointer<LwDocHandle> get _live {
    if (_doc == nullptr) throw StateError('the document has been disposed');
    return _doc;
  }

  Uint8List bytes(LwSpan span) => Uint8List.sublistView(_pool, span.at, span.at + span.len);

  /// The numbers of an array constant given no rows for its elements, read from its raw bytes after its
  /// dimensions; null for any other constant, and for an array of booleans.
  List<num>? rowlessArrayNumbers(int row) {
    final c = constants;
    if (LwConstantKind.of(c.kind(row)) != LwConstantKind.array || c.elementsCount(row) != 0 || c.integer(row) == 0) {
      return null;
    }
    final element = typeViews.element(c.type(row));
    if (element == lwNone) return null;
    final code = types.code(typeViews.resolved(element));
    final size = _numberSizes[code];
    if (size == null) return null;
    final raw = c.raw(row);
    final data = ByteData.sublistView(_pool, raw.at + _dimensionBytes * c.dimsCount(row), raw.at + raw.len);
    return [
      for (var i = 0; i < c.integer(row); i++)
        switch (code) {
          LwTypeCodes.sgl => data.getFloat32(i * size),
          LwTypeCodes.dbl => data.getFloat64(i * size),
          LwTypeCodes.i8 => data.getInt8(i * size),
          LwTypeCodes.i16 => data.getInt16(i * size),
          LwTypeCodes.i32 => data.getInt32(i * size),
          LwTypeCodes.i64 || LwTypeCodes.u64 => data.getInt64(i * size),
          LwTypeCodes.u16 || LwTypeCodes.enumU16 => data.getUint16(i * size),
          LwTypeCodes.u32 || LwTypeCodes.enumU32 => data.getUint32(i * size),
          _ => data.getUint8(i * size),
        },
    ];
  }

  LwUtf8TextRows? _utf8;

  LwUtf8TextRows get _utf8Rows => _utf8 ??= () {
    final rows = utf8Texts;
    final pool = lwPool(_live, _scratch.cast());
    final len = _scratch.value;
    _pool = pool == nullptr || len == 0 ? _emptyRows : pool.asTypedList(len);
    return rows;
  }();

  String text(LwSpan span) {
    final b = bytes(span);
    for (final byte in b) {
      if (byte >= _asciiEnd) return _converted(span);
    }
    return String.fromCharCodes(b);
  }

  String _converted(LwSpan span) {
    final rows = _utf8Rows;
    var lo = 0, hi = rows.length;
    while (lo < hi) {
      final mid = (lo + hi) >>> 1;
      final source = rows.source(mid);
      if (source.at < span.at || source.at == span.at && source.len < span.len) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo < rows.length && rows.source(lo) == span) return utf8.decode(bytes(rows.utf8(lo)));
    return String.fromCharCodes(bytes(span));
  }

  int? find(LwTable table, int key) {
    final row = lwFind(_live, table.index, key);
    return row == lwNone ? null : row;
  }

  RsrcDocument open(int section) {
    _check(lwOpen(_live, section, _out.cast()), 'lw_open');
    final inner = _out.value.cast<LwDocHandle>();
    lwRetain(inner);
    return RsrcDocument._(inner);
  }

  Uint8List emit({bool inflated = false}) {
    final form = inflated ? LwEmitForm.inflated : LwEmitForm.stored;
    final sizing = lwEmit(_live, form.value, nullptr, 0, _scratch.cast());
    if (sizing != LwStatus.bufferTooSmall.value) _check(sizing, 'lw_emit');
    final len = _scratch.value;
    final out = malloc<Uint8>(len == 0 ? 1 : len);
    final status = lwEmit(_doc, form.value, out, len, _scratch.cast());
    if (status != LwStatus.ok.value) {
      malloc.free(out);
      _check(status, 'lw_emit');
    }
    return out.asTypedList(len, finalizer: malloc.nativeFree);
  }

  LwEdit edit() => LwEdit._(this);

  LwSharedDocument share() {
    lwRetain(_live);
    return LwSharedDocument._(_doc.address);
  }

  void dispose() {
    if (_doc == nullptr) return;
    _releaser.detach(this);
    lwRelease(_doc);
    _doc = nullptr;
    _views.fillRange(0, _views.length, null);
    _utf8 = null;
    _pool = _emptyRows;
  }

  bool get isDisposed => _doc == nullptr;
}

final class LwEdit {
  LwEdit._(this.base) {
    _check(lwEditBegin(base._live, _out.cast()), 'lw_edit_begin');
    _edit = _out.value.cast();
  }

  final RsrcDocument base;
  Pointer<LwEditHandle> _edit = nullptr;

  Pointer<LwEditHandle> get _live {
    if (_edit == nullptr) throw StateError('the edit has ended');
    return _edit;
  }

  LwSpan addBytes(Uint8List bytes) {
    final input = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    input.asTypedList(bytes.length).setAll(0, bytes);
    final status = lwEditBytes(_live, input, bytes.length, _span);
    malloc.free(input);
    _check(status, 'lw_edit_bytes');
    return LwSpan.of(_span.ref.at, _span.ref.len);
  }

  void replace(LwRows rows) =>
      _check(lwEditTable(_live, rows.tableId.index, Pointer.fromAddress(rows._address), rows.length), 'lw_edit_table');

  LwCommit commit() {
    final status = lwEditCommit(_live, _out.cast(), _refusal);
    _edit = nullptr;
    if (status == LwStatus.invalidEdit.value) {
      final r = _refusal.ref;
      return LwRefused(
        LwRefusal(r.table < LwTable.values.length ? LwTable.values[r.table] : null, r.field, r.row, LwRule.of(r.rule)),
      );
    }
    _check(status, 'lw_edit_commit');
    return LwCommitted(RsrcDocument._(_out.value.cast()));
  }

  void abort() {
    if (_edit == nullptr) return;
    lwEditAbort(_edit);
    _edit = nullptr;
  }
}

const int _asciiEnd = 0x80;
