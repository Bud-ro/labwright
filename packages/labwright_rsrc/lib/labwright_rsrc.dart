library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'src/native.dart';

part 'src/tables.g.dart';

const int _wordBits = 32;
const int _wordMask = 0xffffffff;
const int _fourccBytes = 4;
const int _byteBits = 8;
const int _byteMask = 0xff;
const int _dimensionBytes = 4;
const Map<LwTypeCode, int> _numberSizes = {
  LwTypeCode.i8: 1, LwTypeCode.u8: 1, LwTypeCode.enumU8: 1, //
  LwTypeCode.i16: 2, LwTypeCode.u16: 2, LwTypeCode.enumU16: 2, //
  LwTypeCode.i32: 4, LwTypeCode.u32: 4, LwTypeCode.enumU32: 4, LwTypeCode.sgl: 4, //
  LwTypeCode.i64: 8, LwTypeCode.u64: 8, LwTypeCode.dbl: 8,
};

extension type const LwSpan(int bits) {
  const LwSpan.of(int at, int len) : bits = at << _wordBits | len;
  int get at => bits >>> _wordBits;
  int get len => bits & _wordMask;
  bool get isEmpty => len == 0;
}

/// The characters packed in `lw_object.short_text` or `lw_constant.label_short`: the bytes from
/// the highest non-zero one down; empty for 0.
String lwShortText(int packed) {
  final codes = <int>[];
  for (var i = _fourccBytes - 1; i >= 0; i--) {
    final code = packed >>> (i * _byteBits) & _byteMask;
    if (code != 0 || codes.isNotEmpty) codes.add(code);
  }
  return String.fromCharCodes(codes);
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

  /// The rows from `first` up to `first + count` hold [value] in [name], found by bisection:
  /// [name] is a field whose rows are in non-decreasing order ([LwFieldFlags.sorted]).
  ({int first, int count}) rowsBy(String name, int value) {
    final info = lwDescribeTable(tableId);
    final f = info.fields.firstWhere((x) => x.name == name);
    if (!f.flags.has(LwFieldFlags.sorted)) throw ArgumentError.value(name, 'name', 'not a sorted field');
    final data = ByteData.sublistView(rowBytes);
    int at(int i) => switch (f.size) {
      1 => data.getUint8(i * info.rowSize + f.offset),
      2 => data.getUint16(i * info.rowSize + f.offset, Endian.host),
      _ => data.getUint32(i * info.rowSize + f.offset, Endian.host),
    };
    int bound(bool Function(int) below) {
      var lo = 0, hi = length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (below(at(mid))) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo;
    }

    final first = bound((v) => v < value);
    return (first: first, count: bound((v) => v <= value) - first);
  }
}

typedef _Rows = ({Uint8List bytes, int address});

final _scratch = malloc<Uint64>();
final _out = malloc<Pointer<Void>>();
final _refusal = malloc<LwRefusalStruct>();
final _span = malloc<LwSpanStruct>();
final _release = Native.addressOf<NativeFunction<Void Function(Pointer<LwDocHandle>)>>(
  lwRelease,
).cast<NativeFinalizerFunction>();
final _releaser = NativeFinalizer(_release);
final _emptyRows = Uint8List(0);
final Uint8List _cataloguePool = _poolOf(nullptr);

Uint8List _pinned(Pointer<LwDocHandle> doc, Pointer<Uint8> bytes, int len) {
  if (bytes == nullptr || len == 0) return _emptyRows;
  if (doc == nullptr) return bytes.asTypedList(len);
  lwRetain(doc);
  return bytes.asTypedList(len, finalizer: _release, token: doc.cast());
}

Uint8List _poolOf(Pointer<LwDocHandle> doc) {
  final pool = lwPool(doc, _scratch.cast());
  return _pinned(doc, pool, _scratch.value);
}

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
  final bytes = _pinned(doc, rows.cast(), count.value * rowSize);
  return (bytes: bytes, address: bytes.isEmpty ? 0 : rows.address);
}

_Rows _builderRows(int byteCount) {
  if (byteCount == 0) return (bytes: _emptyRows, address: 0);
  final rows = calloc<Uint8>(byteCount);
  return (bytes: rows.asTypedList(byteCount, finalizer: calloc.nativeFree), address: rows.address);
}

LwStatus _status(int raw) => LwStatus.values[raw];

void _check(int raw, String operation) {
  if (raw != LwStatus.ok.value) throw RsrcException(_status(raw), operation);
}

/// One meaning of a field whose meaning its selector gives: it holds when the selector's value,
/// masked by [mask], equals [value].
final class LwCaseInfo {
  const LwCaseInfo._(this.value, this.mask, this.type, this.refers);
  final int value;
  final int mask;
  final LwFieldType type;
  final LwTable? refers;
}

final class LwFieldInfo {
  const LwFieldInfo._(
    this.name,
    this.doc,
    this.offset,
    this.size,
    this.type,
    this.isKey,
    this.refers,
    this.values,
    this.flags,
    this.selector,
    this.cases,
  );
  final String name;
  final String doc;
  final int offset;
  final int size;
  final LwFieldType type;
  final bool isKey;
  final LwTable? refers;
  final String? values;
  final LwFieldFlags flags;

  /// The field of the same row this one's meaning depends on, or null.
  final String? selector;
  final List<LwCaseInfo> cases;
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
    LwLayer.values[info.layer],
    [
      for (var f = 0; f < info.fieldCount; f++)
        if ((info.fields + f).ref case final field)
          LwFieldInfo._(
            field.name.cast<Utf8>().toDartString(),
            field.doc.cast<Utf8>().toDartString(),
            field.offset,
            field.size,
            LwFieldType.values[field.type],
            field.isKey != 0,
            field.refers < LwTable.values.length ? LwTable.values[field.refers] : null,
            _cstrOrNull(field.values),
            LwFieldFlags(field.flags),
            _cstrOrNull(field.selector),
            [
              for (var k = 0; k < field.caseCount; k++)
                if ((field.cases + k).ref case final c)
                  LwCaseInfo._(
                    c.value,
                    c.mask,
                    LwFieldType.values[c.type],
                    c.refers < LwTable.values.length ? LwTable.values[c.refers] : null,
                  ),
            ],
          ),
    ],
  );
}

final class RsrcDocument with _LwDocumentTables implements Finalizable {
  RsrcDocument._(this._doc) {
    _releaser.attach(this, _doc.cast(), detach: this);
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
  Uint8List? _pool;
  final List<LwRows?> _views = List.filled(LwTable.values.length, null);

  Uint8List get pool => _pool ??= _poolOf(_live);

  @override
  T _view<T extends LwRows>(LwTable table, int rowSize, T Function(RsrcDocument, _Rows) make) =>
      (_views[table.index] ??= () {
            final rows = make(this, _rowsOf(_live, table, rowSize));
            lwPool(_doc, _scratch.cast());
            if (_scratch.value != _pool?.length) _pool = null;
            return rows;
          }())
          as T;

  Pointer<LwDocHandle> get _live {
    if (_doc == nullptr) throw StateError('the document has been disposed');
    return _doc;
  }

  Uint8List bytes(LwSpan span) => Uint8List.sublistView(pool, span.at, span.at + span.len);

  /// The numbers of an array constant given no rows for its elements, read from its raw bytes after its
  /// dimensions; null for any other constant, and for an array of booleans.
  List<num>? rowlessArrayNumbers(int row) {
    final c = constants;
    if (LwConstantKind.of(c.kind(row)) != LwConstantKind.array || c.elementsCount(row) != 0 || c.integer(row) == 0) {
      return null;
    }
    final element = typeViews.element(c.type(row));
    if (element == lwNone) return null;
    final code = LwTypeCode.of(types.code(typeViews.resolved(element)));
    final size = _numberSizes[code];
    if (code == null || size == null) return null;
    final raw = c.raw(row);
    final data = ByteData.sublistView(pool, raw.at + _dimensionBytes * c.dimsCount(row), raw.at + raw.len);
    return [
      for (var i = 0; i < c.integer(row); i++)
        switch (code) {
          LwTypeCode.sgl => data.getFloat32(i * size),
          LwTypeCode.dbl => data.getFloat64(i * size),
          LwTypeCode.i8 => data.getInt8(i * size),
          LwTypeCode.i16 => data.getInt16(i * size),
          LwTypeCode.i32 => data.getInt32(i * size),
          LwTypeCode.i64 || LwTypeCode.u64 => data.getInt64(i * size),
          LwTypeCode.u16 || LwTypeCode.enumU16 => data.getUint16(i * size),
          LwTypeCode.u32 || LwTypeCode.enumU32 => data.getUint32(i * size),
          _ => data.getUint8(i * size),
        },
    ];
  }

  String text(LwSpan span) {
    final b = bytes(span);
    for (final byte in b) {
      if (byte >= _asciiEnd) return _converted(span);
    }
    return String.fromCharCodes(b);
  }

  String _converted(LwSpan span) {
    final rows = utf8Texts;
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

  /// Releases this object's hold on the native document and drops its cached views; using this
  /// object afterwards throws a [StateError], and a second call does nothing. Row views and pool
  /// bytes handed out earlier each pin the document, so its memory is freed only once they, too, are
  /// unreachable.
  void dispose() {
    if (_doc == nullptr) return;
    _releaser.detach(this);
    lwRelease(_doc);
    _doc = nullptr;
    _views.fillRange(0, _views.length, null);
    _pool = null;
  }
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
        LwRefusal(
          r.table < LwTable.values.length ? LwTable.values[r.table] : null,
          r.field,
          r.row,
          LwRule.values[r.rule],
        ),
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
