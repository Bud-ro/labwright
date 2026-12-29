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

/// A parsed RSRC file, which owns the native memory of its model.
///
/// [doc] and every view reached from it read that memory in place and are valid only while this document is
/// reachable and not released: keep a reference to it for as long as any view is used. [release] frees the
/// memory at once; a finalizer frees it once the document is unreachable.
final class LwDocument implements Finalizable {
  LwDocument._(this._handle) : doc = LwDoc._(_handle.address) {
    _finalizer.attach(this, _handle.cast(), detach: this);
  }

  /// Parses the RSRC file [bytes] are or carry, as [source] says. Throws [LwException] when they hold none
  /// there or it does not parse.
  factory LwDocument.parse(Uint8List bytes, {LwDocSource source = LwDocSource.rsrc}) =>
      LwDocument._(Pointer.fromAddress(_parse(bytes, source)));

  /// Parses as [LwDocument.parse] does on another isolate, and gives the document to this one.
  static Future<LwDocument> parseInBackground(Uint8List bytes, {LwDocSource source = LwDocSource.rsrc}) async =>
      LwDocument._(Pointer.fromAddress(await Isolate.run(() => _parse(bytes, source))));

  static int _parse(Uint8List bytes, LwDocSource source) {
    if (_lwAbiVersion() != lwAbiVersion) {
      throw StateError('the native library is not the one the binding was generated for');
    }
    final input = malloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    final out = malloc<Pointer<LwDocStruct>>();
    try {
      input.asTypedList(bytes.length).setAll(0, bytes);
      final status = LwStatus.of(_lwParse(input, bytes.length, source.value, out));
      if (status != LwStatus.ok) throw LwException(status, 'lw_parse');
      return out.value.address;
    } finally {
      malloc.free(input);
      malloc.free(out);
    }
  }

  static final _finalizer = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<LwDocStruct>)>>(_lwFree).cast(),
  );
  static final _bytesFree = Native.addressOf<NativeFunction<Void Function(Pointer<Uint8>)>>(
    _lwBytesFree,
  ).cast<NativeFinalizerFunction>();

  final Pointer<LwDocStruct> _handle;
  bool _released = false;

  /// The model of the file.
  final LwDoc doc;

  /// The RSRC file of the document, or of [of], a file it holds, its compressed resources written as [form]
  /// says. The bytes are native memory that the garbage collector frees.
  Uint8List emit(LwDocForm form, {LwDoc? of}) {
    if (_released) throw StateError('the document is released');
    final bytes = malloc<Pointer<Uint8>>();
    final len = malloc<Size>();
    try {
      final doc = of == null ? _handle : Pointer<LwDocStruct>.fromAddress(of.address);
      final status = LwStatus.of(_lwEmit(doc, form.value, bytes, len));
      if (status != LwStatus.ok) throw LwException(status, 'lw_emit');
      return bytes.value.asTypedList(len.value, finalizer: _bytesFree);
    } finally {
      malloc.free(bytes);
      malloc.free(len);
    }
  }

  /// Frees the native memory of the document; every view of it is invalid from then on.
  void release() {
    if (_released) return;
    _released = true;
    _finalizer.detach(this);
    _lwFree(_handle);
  }
}

/// What a document says of itself beyond its members.
extension LwDocVersion on LwDoc {
  /// The version of LabVIEW that saved the file, or null when it records none.
  LwVersion? get version => versions.where((s) => s.id == _savedBy).firstOrNull?.version;
}

const _savedBy = 4;

/// What the library knows of the format, static data that lives as long as the process.
LwCatalog get lwCatalog => LwCatalog._(_lwGetCatalog().address);

/// A native call that returned a status other than ok.
final class LwException implements Exception {
  const LwException(this.status, this.operation);

  final LwStatus status;

  /// The native function that returned it, such as `lw_parse`.
  final String operation;

  @override
  String toString() => 'LwException: $operation returned ${status.name}';
}

/// A struct of the model by its name in the description and its address, which [memberValues] reads generically.
final class LwRef {
  const LwRef(this.type, this.address);

  final String type;
  final int address;

  /// The name and value of each member of the struct, a struct as an [LwRef] and a list of structs as a list
  /// of them.
  List<(String, Object?)> get memberValues => _members(type, address);

  @override
  bool operator ==(Object other) => other is LwRef && other.type == type && other.address == address;

  @override
  int get hashCode => Object.hash(type, address);
}

/// A run of items in native memory, read lazily: each item is read where it lies when it is reached.
final class LwSlice<T> extends ListBase<T> {
  LwSlice._(int slice, this._stride, this._at) : _base = _ptr(slice), length = _u64(slice + _word);

  final int _base;
  final int _stride;
  final T Function(int address) _at;

  @override
  final int length;

  @override
  set length(int value) => throw UnsupportedError('a list of the model cannot change');

  @override
  T operator [](int index) => _at(_base + RangeError.checkValidIndex(index, this, 'index', length) * _stride);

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

Uint8List _u8s(int slice) => _u8n(_ptr(slice), _len(slice));
Uint16List _u16s(int slice) => _u16n(_ptr(slice), _len(slice));
Uint32List _u32s(int slice) => _u32n(_ptr(slice), _len(slice));
Int32List _i32s(int slice) => _i32n(_ptr(slice), _len(slice));
Uint8List _u8n(int a, int n) => n == 0 ? Uint8List(0) : Pointer<Uint8>.fromAddress(a).asTypedList(n);
Uint16List _u16n(int a, int n) => n == 0 ? Uint16List(0) : Pointer<Uint16>.fromAddress(a).asTypedList(n);
Uint32List _u32n(int a, int n) => n == 0 ? Uint32List(0) : Pointer<Uint32>.fromAddress(a).asTypedList(n);
Int32List _i32n(int a, int n) => n == 0 ? Int32List(0) : Pointer<Int32>.fromAddress(a).asTypedList(n);
Float32List _f32n(int a, int n) => Pointer<Float>.fromAddress(a).asTypedList(n);
Float64List _f64n(int a, int n) => Pointer<Double>.fromAddress(a).asTypedList(n);

T? _maybe<T>(int pointer, T Function(int address) at) => pointer == 0 ? null : at(pointer);

LwRef? _ref(String type, int? address) => address == null ? null : LwRef(type, address);

List<LwRef?>? _refs(String type, List<Object?>? views) =>
    views == null ? null : [for (final v in views) _ref(type, v as int?)];
