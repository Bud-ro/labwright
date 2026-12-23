/// The Dart binding of the native RSRC reader, whose C header documents every table and field.
///
/// Absent values follow one convention. A row is an int, numbered from 0, and a field or an [LwRows] `find`
/// that names no row gives [lwNone], as the native reader does. A getter of a Dart type, an [LwTable] or an
/// open enumeration, gives null when the native field holds a value the type does not name.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native.dart';

part 'tables.g.dart';

const int _wordBits = 32;
const int _wordMask = 0xffffffff;
const int _fourccBytes = 4;
const int _byteBits = 8;
const int _byteMask = 0xff;
const int _dimensionBytes = 4;
const int _majorShift = 24;
const int _minorShift = 20;
const int _patchShift = 16;
const int _nibbleBits = 4;
const int _nibbleMask = 0xf;
const int _decimal = 10;
const int _widestNumber = 8;

/// A run of bytes of a document's pool: its offset and length packed in one integer.
extension type const LwSpan(int bits) {
  const LwSpan.of(int at, int len) : bits = at << _wordBits | len;
  int get at => bits >>> _wordBits;
  int get len => bits & _wordMask;
  bool get isEmpty => len == 0;
}

/// The four characters of a big-endian fourcc word.
String lwFourccText(int fourcc) =>
    String.fromCharCodes([for (var i = _fourccBytes - 1; i >= 0; i--) fourcc >>> (i * _byteBits) & _byteMask]);

/// The major, minor and patch numbers of a version word laid out as lw_version.version.
({int major, int minor, int patch}) lwVersionNumbers(int version) {
  final bcd = version >>> _majorShift & _byteMask;
  return (
    major: (bcd >>> _nibbleBits) * _decimal + (bcd & _nibbleMask),
    minor: version >>> _minorShift & _nibbleMask,
    patch: version >>> _patchShift & _nibbleMask,
  );
}

/// The big-endian fourcc word of four characters.
int lwFourccOf(String text) {
  if (text.length != _fourccBytes) throw ArgumentError.value(text, 'text', 'not four characters');
  return text.codeUnits.fold(0, (word, unit) => word << _byteBits | unit & _byteMask);
}

/// A native call that returned a status other than ok.
final class LwException implements Exception {
  const LwException(this.status, this.operation);

  /// The status the call returned.
  final LwStatus status;

  /// The native function that returned it, such as `lw_parse`.
  final String operation;
  @override
  String toString() => 'LwException: $operation returned ${status.name}';
}

/// Why a commit was refused: the rule an edited row breaks.
final class LwRefusal {
  const LwRefusal(this.table, this.fieldIndex, this.row, this.rule);

  /// The table of the row that breaks the rule.
  final LwTable? table;

  /// The field that breaks it, an index into the fields of the table's description (`lwDescribeTable` of `package:labwright_rsrc/description.dart`).
  final int fieldIndex;

  /// The row that breaks it.
  final int row;

  /// The rule it breaks.
  final LwRule rule;
  @override
  String toString() => 'LwRefusal(${table?.name}, field $fieldIndex, row $row, ${rule.name})';
}

/// The outcome of [LwEdit.commit].
sealed class LwCommit {
  const LwCommit();
}

/// A commit that produced a new document.
final class LwCommitted extends LwCommit {
  const LwCommitted(this.document);

  /// The new document, which shares nothing with the base and which the caller owns and disposes.
  final LwDocument document;
}

/// A commit the library refused.
final class LwRefused extends LwCommit {
  const LwRefused(this.refusal);

  /// The first rule the new tables break.
  final LwRefusal refusal;
}

/// A native document on its way to another isolate, which turns it back into an [LwDocument] with
/// [LwDocument.receive].
///
/// [LwDocument.move] makes one that carries ownership: the receiving isolate owns the document and disposes
/// it. Receive it exactly once: one never received leaks the document, and one received twice frees it
/// twice. [LwDocument.lend] makes one that carries a borrow: the received document must not be disposed,
/// and the lending owner must not dispose its document until the borrower has finished with it.
final class LwSentDocument {
  const LwSentDocument._(this.address, {required this.owned});

  /// The address of the native document.
  final int address;

  /// Whether the receiver owns the document.
  final bool owned;
}

/// The rows of one table of a document or of the catalog, read in place. The rows of a document are invalid
/// once the document is disposed.
abstract base class LwRows {
  LwRows(this.document, this.rowBytes, this.length, this._address);

  /// The document the rows belong to; null for catalog rows and for a builder.
  final LwDocument? document;

  /// The bytes of the rows, laid out as the native row type.
  final Uint8List rowBytes;

  /// The number of rows.
  final int length;
  final int _address;

  /// The table the rows are rows of.
  LwTable get tableId;

  List<String> _texts(LwTable table, int first, int count) {
    final doc = document!;
    final span = table == LwTable.texts ? doc.texts.text : doc.derivedTexts.text;
    return [for (var k = first; k < first + count; k++) doc.text(span(k))];
  }

  int _find(int key) => lwFind(document?._live ?? nullptr, tableId.index, key);

  ({int first, int count}) _rowsBy(int Function(int) at, int value) {
    int bound(bool Function(int) below) {
      var lo = 0, hi = length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        below(at(mid)) ? lo = mid + 1 : hi = mid;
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
final _emptyRows = Uint8List(0);
final Uint8List _catalogPool = _poolOf(nullptr);

Uint8List _view(Pointer<Uint8> bytes, int len) => bytes == nullptr || len == 0 ? _emptyRows : bytes.asTypedList(len);

Uint8List _poolOf(Pointer<LwDocHandle> doc) {
  final pool = lwPool(doc, _scratch.cast());
  return _view(pool, _scratch.value);
}

String _catalogText(int at, int len) => utf8.decode(Uint8List.sublistView(_catalogPool, at, at + len));
final String? _layoutMismatch = () {
  final count = lwTableCount();
  if (count != LwTable.values.length) {
    return 'the native library has $count tables, this binding ${LwTable.values.length}';
  }
  for (final table in LwTable.values) {
    final size = lwRowSize(table.index);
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
  final bytes = _view(rows.cast(), count.value * rowSize);
  return (bytes: bytes, address: bytes.isEmpty ? 0 : rows.address);
}

_Rows _builderRows(int byteCount) {
  if (byteCount == 0) return (bytes: _emptyRows, address: 0);
  final rows = calloc<Uint8>(byteCount);
  return (bytes: rows.asTypedList(byteCount, finalizer: calloc.nativeFree), address: rows.address);
}

LwStatus _status(int raw) => LwStatus.values[raw];

void _check(int raw, String operation) {
  if (raw != LwStatus.ok.value) throw LwException(_status(raw), operation);
}

/// A parsed file, whose tables are read in place from native memory.
///
/// A document from [parse], [parsePng] or a commit owns its native document, and its owner frees it with
/// [dispose] once nothing uses it any more; a document that is never disposed leaks, and nothing frees it
/// behind the owner's back. Everything read from a document, its rows, its pool bytes and its [inner]
/// documents, is invalid after [dispose], including in other isolates it was lent to. A document from
/// [inner], or received from [lend], is borrowed and has no [dispose] of its own. Reading a table or the
/// pool of a disposed document throws a [StateError], and so does every read when the native reader's row
/// layouts differ from this binding's.
final class LwDocument with _LwDocumentTables {
  LwDocument._(this._doc, {required bool owned}) : _owned = owned;

  /// Parses [bytes], the bytes of an RSRC file. Throws an [LwException] with the status `lw_parse` returns
  /// when it cannot.
  factory LwDocument.parse(Uint8List bytes) => _parsed(bytes, lwParse, 'lw_parse');

  /// Parses the RSRC file that [bytes], a PNG image, carries. Throws an [LwException] with the status
  /// `lw_parse_png` returns when it cannot.
  factory LwDocument.parsePng(Uint8List bytes) => _parsed(bytes, lwParsePng, 'lw_parse_png');

  static LwDocument _parsed(
    Uint8List bytes,
    int Function(Pointer<Uint8>, int, Pointer<Pointer<LwDocHandle>>) parse,
    String operation,
  ) {
    final input = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    try {
      input.asTypedList(bytes.length).setAll(0, bytes);
      _check(parse(input, bytes.length, _out.cast()), operation);
      return LwDocument._(_out.value.cast(), owned: true);
    } finally {
      malloc.free(input);
    }
  }

  /// The document [sent] carries, received from another isolate: owned when [move] sent it, borrowed when
  /// [lend] did.
  factory LwDocument.receive(LwSentDocument sent) =>
      LwDocument._(Pointer<LwDocHandle>.fromAddress(sent.address), owned: sent.owned);

  Pointer<LwDocHandle> _doc;
  final bool _owned;
  Uint8List? _pool;
  final List<LwRows?> _tables = List.filled(LwTable.values.length, null);

  /// The bytes every span of the document's rows points into. Reading a derived table may lengthen the
  /// pool; this getter then gives the longer pool, but a list obtained from it earlier keeps its length and may
  /// not reach the spans of the new rows.
  Uint8List get pool => _pool ??= _poolOf(_live);

  @override
  T _table<T extends LwRows>(LwTable table, int rowSize, T Function(LwDocument, _Rows) make) =>
      (_tables[table.index] ??= () {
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

  /// The bytes of [span].
  Uint8List bytes(LwSpan span) => Uint8List.sublistView(pool, span.at, span.at + span.len);

  /// The numbers of an array constant given no rows for its elements, read from its raw bytes after its
  /// dimensions; null for any other constant, and for an array of booleans.
  List<num>? rowlessArrayNumbers(int row) {
    final c = constants;
    if (c.kind(row) != LwConstantKind.array || c.elementsCount(row) != 0 || c.integer(row) == 0) {
      return null;
    }
    final element = typeViews.element(c.type(row));
    if (element == lwNone) return null;
    final codes = LwCatalog.typeCodes;
    final code = codes.find(types.code(typeViews.resolved(element)));
    if (code == lwNone) return null;
    final size = codes.width(code), numeric = codes.numericKind(code);
    if (size > _widestNumber || numeric == LwNumericKind.none || numeric == LwNumericKind.complex) return null;
    final raw = c.raw(row);
    final data = ByteData.sublistView(pool, raw.at + _dimensionBytes * c.dimensionsCount(row), raw.at + raw.len);
    return [
      for (var i = 0; i < c.integer(row); i++)
        switch ((numeric, size)) {
          (LwNumericKind.float, 4) => data.getFloat32(i * size),
          (LwNumericKind.float, _) => data.getFloat64(i * size),
          (LwNumericKind.signed, 1) => data.getInt8(i * size),
          (LwNumericKind.signed, 2) => data.getInt16(i * size),
          (LwNumericKind.signed, 4) => data.getInt32(i * size),
          (_, 8) => data.getInt64(i * size),
          (_, 2) => data.getUint16(i * size),
          (_, 4) => data.getUint32(i * size),
          _ => data.getUint8(i * size),
        },
    ];
  }

  /// The text of [span], a text span of this document's rows, decoded from the code page the file holds it
  /// in. A span of other bytes is read as Latin-1 when it has no row of [utf8Texts].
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

  /// The document nested in [section], a row of [sections] whose body is a file. It is borrowed: this
  /// document owns it, it is invalid once this document is disposed, and it is never disposed itself.
  /// Throws an [LwException] for any other section.
  LwDocument inner(int section) {
    _check(lwInner(_live, section, _out.cast()), 'lw_inner');
    return LwDocument._(_out.value.cast(), owned: false);
  }

  /// The file as bytes, in [form]. Throws an [LwException] with the status `lw_emit` returns when it cannot.
  Uint8List emit([LwEmitForm form = LwEmitForm.stored]) {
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

  /// Hands this document to another isolate, which receives it with [LwDocument.receive] exactly once and
  /// owns it from then on. This object lets go of it without freeing it: using it afterwards throws a
  /// [StateError], [dispose] does nothing, and rows read from it earlier stay valid only until the new
  /// owner disposes it. Throws a [StateError] for a borrowed document.
  LwSentDocument move() {
    if (!_owned) throw StateError('a borrowed document cannot be moved');
    final sent = LwSentDocument._(_live.address, owned: true);
    _forget();
    return sent;
  }

  /// Lends this document to another isolate, which receives it with [LwDocument.receive] as a borrowed
  /// document. This object stays the owner, and must not be disposed until the borrower has finished.
  LwSentDocument lend() => LwSentDocument._(_live.address, owned: false);

  /// Frees the native document, its inner documents, and everything read from it, and drops the cached
  /// views. Nothing may read the document or its rows, here or in another isolate, during or after the
  /// call. Using this object afterwards throws a [StateError], and a second call does nothing. Throws a
  /// [StateError] for a borrowed document, which its owner frees.
  void dispose() {
    if (!_owned) throw StateError('a borrowed document is freed by its owner');
    if (_doc == nullptr) return;
    lwFree(_doc);
    _forget();
  }

  void _forget() {
    _doc = nullptr;
    _tables.fillRange(0, _tables.length, null);
    _pool = null;
  }
}

/// What the edit import adds to [LwDocument].
extension LwDocumentEdit on LwDocument {
  /// An edit that starts from this document, which must not be disposed until the edit has ended.
  LwEdit edit() => LwEdit._(this);
}

/// Replacements of whole tables of a document, committed together into a new document.
///
/// End every edit with [commit] or [abort]: an edit that is neither leaks its native edit. The edit does not
/// hold its [base], which must outlive it. Every call after the edit has ended throws a [StateError]. Replacing a table renumbers its
/// rows, so replace every table whose rows refer into it as well.
final class LwEdit {
  LwEdit._(this.base) {
    _check(lwEditBegin(base._live, _out.cast()), 'lw_edit_begin');
    _edit = _out.value.cast();
  }

  /// The document the edit starts from.
  final LwDocument base;
  Pointer<LwEditHandle> _edit = nullptr;

  Pointer<LwEditHandle> get _live {
    if (_edit == nullptr) throw StateError('the edit has ended');
    return _edit;
  }

  /// Adds [bytes] to the pool of the new document and returns where they lie. Throws an [LwException] when
  /// `lw_edit_bytes` fails.
  LwSpan addBytes(Uint8List bytes) {
    final input = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    input.asTypedList(bytes.length).setAll(0, bytes);
    final status = lwEditBytes(_live, input, bytes.length, _span);
    malloc.free(input);
    _check(status, 'lw_edit_bytes');
    return LwSpan.of(_span.ref.at, _span.ref.len);
  }

  /// Replaces the table of [rows] with [rows], which a builder usually holds. Throws an [LwException] when
  /// `lw_edit_table` fails.
  void replace(LwRows rows) =>
      _check(lwEditTable(_live, rows.tableId.index, Pointer.fromAddress(rows._address), rows.length), 'lw_edit_table');

  /// Ends the edit: the new document, or why the reader refused it. Throws an [LwException] for any other
  /// failure of `lw_edit_commit`.
  LwCommit commit() {
    final status = lwEditCommit(_live, _out.cast(), _refusal);
    _edit = nullptr;
    if (status == LwStatus.invalidEdit.value) {
      final r = _refusal.ref;
      return LwRefused(
        LwRefusal(
          r.table < LwTable.values.length ? LwTable.values[r.table] : null,
          r.fieldIndex,
          r.row,
          LwRule.values[r.rule],
        ),
      );
    }
    _check(status, 'lw_edit_commit');
    return LwCommitted(LwDocument._(_out.value.cast(), owned: true));
  }

  /// Ends the edit without a new document.
  void abort() {
    if (_edit == nullptr) return;
    lwEditAbort(_edit);
    _edit = nullptr;
  }
}

const int _asciiEnd = 0x80;
