/// The Dart binding of the native library under native/rsrc: [LwDocument.parse] gives the model of a file,
/// read in place through views generated from the library's JSON description.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

part 'model.g.dart';

/// Native memory a parse returned, which every view, list and byte list reached from it keeps reachable, so a
/// finalizer frees it only once none of them is reachable either.
abstract base class _Owner implements Finalizable {
  _Owner(this._handle) {
    _finalizer.attach(this, _handle, detach: this);
  }

  static final _finalizer = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(_lwFree).cast(),
  );

  final Pointer<Void> _handle;
  bool _released = false;

  /// Frees the native memory at once; every view of it is invalid from then on.
  void release() {
    if (_released) return;
    _released = true;
    _finalizer.detach(this);
    _lwFree(_handle);
  }

  Uint8List _emitted(String operation, int Function(Pointer<Pointer<Uint8>> bytes, Pointer<Size> len) emit) {
    if (_released) throw StateError('the native memory is released');
    final bytes = malloc<Pointer<Uint8>>();
    final len = malloc<Size>();
    try {
      final status = LwStatus.of(emit(bytes, len));
      if (status != LwStatus.ok) throw LwException(status, operation);
      return bytes.value.asTypedList(len.value, finalizer: _bytesFree);
    } finally {
      malloc.free(bytes);
      malloc.free(len);
    }
  }

  static final _bytesFree = Native.addressOf<NativeFunction<Void Function(Pointer<Uint8>)>>(
    _lwBytesFree,
  ).cast<NativeFinalizerFunction>();
}

/// The address of what [parse] gives for [bytes] copied into native memory, or an [LwException] of [operation].
int _parsed(
  Uint8List bytes,
  String operation,
  int Function(Pointer<Uint8> bytes, int len, Pointer<Pointer<Void>> out) parse,
) {
  if (_lwAbiVersion() != lwAbiVersion) {
    throw StateError('the native library is not the one the binding was generated for');
  }
  final input = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
  final out = malloc<Pointer<Void>>();
  try {
    input.asTypedList(bytes.length).setAll(0, bytes);
    final status = LwStatus.of(parse(input, bytes.length, out));
    if (status != LwStatus.ok) throw LwException(status, operation);
    return out.value.address;
  } finally {
    malloc.free(input);
    malloc.free(out);
  }
}

/// A parsed RSRC file, which owns the native memory of its model.
///
/// [doc] and every view, list and byte list reached from it read that memory in place, and each keeps this
/// document reachable, so a finalizer frees the memory only once none of them is reachable either. [release]
/// frees it at once, after which none of them may be read.
final class LwDocument extends _Owner {
  LwDocument._(int address) : super(Pointer.fromAddress(address)) {
    doc = LwDoc._(address, this);
  }

  /// Parses the RSRC file [bytes] are or carry, as [source] says. Throws [LwException] when they hold none
  /// there or it does not parse.
  factory LwDocument.parse(Uint8List bytes, {LwDocSource source = LwDocSource.rsrc}) =>
      LwDocument._(_parse(bytes, source));

  /// Parses as [LwDocument.parse] does on another isolate, and gives the document to this one.
  static Future<LwDocument> parseInBackground(Uint8List bytes, {LwDocSource source = LwDocSource.rsrc}) async =>
      LwDocument._(await Isolate.run(() => _parse(bytes, source)));

  static int _parse(Uint8List bytes, LwDocSource source) =>
      _parsed(bytes, 'lw_parse', (input, len, out) => _lwParse(input, len, source.value, out.cast()));

  /// The model of the file.
  late final LwDoc doc;

  /// The RSRC file of the document, or of [of], a file it holds, its compressed resources written as [form]
  /// says. The bytes are native memory that the garbage collector frees.
  Uint8List emit(LwDocForm form, {LwDoc? of}) {
    if (of != null && !identical(of._owner, this)) throw ArgumentError.value(of, 'of', 'not a file of this document');
    final doc = of == null ? _handle.cast<LwDocStruct>() : Pointer<LwDocStruct>.fromAddress(of.address);
    return _emitted('lw_emit', (bytes, len) => _lwEmit(doc, form.value, bytes, len));
  }
}

/// A parsed value that LabVIEW flattens outside an RSRC file, such as a property of a project file holds, which
/// owns the native memory of its model as an [LwDocument] does.
final class LwFlattenedValue extends _Owner {
  LwFlattenedValue._(int address) : super(Pointer.fromAddress(address)) {
    flattened = LwFlattened._(address, this);
  }

  /// Parses [bytes] as a value of [kind], a type pool in the layout of the LabVIEW of [version], the word a
  /// project file's `LVVersion` spells in hex. Throws [LwException] when they hold no such value or one the
  /// library does not write back to the same bytes.
  factory LwFlattenedValue.parse(Uint8List bytes, LwFlattenedKind kind, int version) => LwFlattenedValue._(
    _parsed(
      bytes,
      'lw_parse_flattened',
      (input, len, out) => _lwParseFlattened(input, len, kind.value, version, out.cast()),
    ),
  );

  /// The model of the value.
  late final LwFlattened flattened;

  /// The bytes of the value. They are native memory that the garbage collector frees.
  Uint8List emit() => _emitted('lw_emit_flattened', (bytes, len) => _lwEmitFlattened(_handle.cast(), bytes, len));
}

/// What the library knows of the format, static data that lives as long as the process.
LwCatalog get lwCatalog => LwCatalog._(_lwGetCatalog().address, null);

/// A native call that returned a status other than ok.
final class LwException implements Exception {
  const LwException(this.status, this.operation);

  final LwStatus status;

  /// The native function that returned it, such as `lw_parse`.
  final String operation;

  @override
  String toString() => 'LwException: $operation returned ${status.name}';
}

/// A struct of the model: the address of the native memory it lies in and the document or value that owns that
/// memory, which the view keeps reachable; the catalog's views have no owner. Two views are equal when they lie at
/// one address.
abstract base class LwView implements Finalizable {
  LwView._(this.address, this._owner);

  final int address;
  final _Owner? _owner;

  @override
  bool operator ==(Object other) => other is LwView && other.address == address;

  @override
  int get hashCode => address.hashCode;
}

/// A struct of the model by its name in the description, which [memberValues] reads generically.
final class LwRef implements Finalizable {
  LwRef(this.type, LwView view) : address = view.address, _owner = view._owner;

  final String type;
  final int address;
  final _Owner? _owner;

  /// The name and value of each member of the struct, a struct as an [LwRef] and a list of structs as a list
  /// of them.
  List<(String, Object?)> get memberValues => _members(type, address, _owner);

  @override
  bool operator ==(Object other) => other is LwRef && other.type == type && other.address == address;

  @override
  int get hashCode => Object.hash(type, address);
}

/// A run of items in native memory, read lazily: each item is read where it lies when it is reached. The list
/// keeps the document or value that owns the memory reachable.
final class LwSlice<T> extends ListBase<T> implements Finalizable {
  LwSlice._(int slice, this._stride, this._at, this._owner) : _base = _ptr(slice), length = _u64(slice + _word);

  final int _base;
  final int _stride;
  final T Function(int address, _Owner? owner) _at;
  final _Owner? _owner;

  @override
  final int length;

  @override
  set length(int value) => throw UnsupportedError('a list of the model cannot change');

  @override
  T operator [](int index) => _at(_base + RangeError.checkValidIndex(index, this, 'index', length) * _stride, _owner);

  @override
  void operator []=(int index, T value) => throw UnsupportedError('a list of the model cannot change');
}

const _word = 8;

int _u8(int a) => Pointer<Uint8>.fromAddress(a).value;
int _u16(int a) => Pointer<Uint16>.fromAddress(a).value;
int _u32(int a) => Pointer<Uint32>.fromAddress(a).value;
int _u64(int a) => Pointer<Uint64>.fromAddress(a).value;
int _i16(int a) => Pointer<Int16>.fromAddress(a).value;
int _i32(int a) => Pointer<Int32>.fromAddress(a).value;
int _i64(int a) => Pointer<Int64>.fromAddress(a).value;
double _f32(int a) => Pointer<Float>.fromAddress(a).value;
double _f64(int a) => Pointer<Double>.fromAddress(a).value;
int _ptr(int a) => Pointer<IntPtr>.fromAddress(a).value;
int _len(int slice) => _u64(slice + _word);

String _text(int slice) {
  final len = _len(slice);
  return len == 0 ? '' : utf8.decode(Pointer<Uint8>.fromAddress(_ptr(slice)).asTypedList(len));
}

Uint8List _u8s(int slice, _Owner? o) => _u8n(_ptr(slice), _len(slice), o);
Uint16List _u16s(int slice, _Owner? o) => _u16n(_ptr(slice), _len(slice), o);
Uint32List _u32s(int slice, _Owner? o) => _u32n(_ptr(slice), _len(slice), o);
Int32List _i32s(int slice, _Owner? o) => _i32n(_ptr(slice), _len(slice), o);
Uint8List _u8n(int a, int n, _Owner? o) =>
    n == 0 ? Uint8List(0) : _kept(Pointer<Uint8>.fromAddress(a).asTypedList(n), o);
Uint16List _u16n(int a, int n, _Owner? o) =>
    n == 0 ? Uint16List(0) : _kept(Pointer<Uint16>.fromAddress(a).asTypedList(n), o);
Uint32List _u32n(int a, int n, _Owner? o) =>
    n == 0 ? Uint32List(0) : _kept(Pointer<Uint32>.fromAddress(a).asTypedList(n), o);
Int32List _i32n(int a, int n, _Owner? o) =>
    n == 0 ? Int32List(0) : _kept(Pointer<Int32>.fromAddress(a).asTypedList(n), o);
Float32List _f32n(int a, int n, _Owner? o) => _kept(Pointer<Float>.fromAddress(a).asTypedList(n), o);
Float64List _f64n(int a, int n, _Owner? o) => _kept(Pointer<Double>.fromAddress(a).asTypedList(n), o);

/// The document or value each byte list read in place keeps reachable.
final _owners = Expando<_Owner>();

T _kept<T extends TypedData>(T list, _Owner? owner) {
  if (owner != null) _owners[list] = owner;
  return list;
}

T? _maybe<T>(int pointer, T Function(int address) at) => pointer == 0 ? null : at(pointer);

LwRef? _ref(String type, LwView? view) => view == null ? null : LwRef(type, view);

List<LwRef?>? _refs(String type, List<LwView?>? views) => views == null ? null : [for (final v in views) _ref(type, v)];
