import 'dart:ffi';
import 'dart:typed_data';

import '../generated/doc_native.dart';
import '../generated/doc_tables.dart';
import '../viparse.dart' show ViFormatException;

typedef LooseSection = ({int tag, int index, int secRel, Uint8List stored, Uint8List bytes, bool compressed});

Never _fail(int status, int detail) {
  final failure = NativeStatus.values[status];
  if (failure == NativeStatus.outOfMemory) throw const OutOfMemoryError();
  throw ViFormatException(failure.describe(detail));
}

final class _Block implements Finalizable {
  _Block(this.pointer);
  final Pointer<Void> pointer;
}

final Pointer<NativeFinalizerFunction> _free = Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(
  lwFree,
).cast();
final NativeFinalizer _finalizer = NativeFinalizer(_free);
final Expando<_Block> _blockOf = Expando<_Block>();

final class NativeDoc {
  NativeDoc._(this._block, Uint8List bytes) : tables = bindTables(bytes);
  factory NativeDoc._adopt(int address) {
    final pointer = Pointer<Uint64>.fromAddress(address);
    final size = pointer.value;
    final bytes = pointer.cast<Uint8>().asTypedList(size);
    final block = _Block(pointer.cast());
    _finalizer.attach(block, block.pointer, detach: block, externalSize: size);
    _blockOf[bytes] = block;
    return NativeDoc._(block, bytes);
  }
  final DocTables tables;
  _Block? _block;
  bool get isDisposed => _block == null;
  void dispose() {
    final block = _block;
    if (block == null) return;
    _block = null;
    _finalizer.detach(block);
    lwFree(block.pointer);
  }
}

int _parseFlags({required bool heaps, required bool spans}) =>
    (heaps ? ParseFlag.heaps : 0) | (spans ? ParseFlag.spans : 0);

NativeDoc parseNative(Uint8List file, {required bool heaps, bool spans = false}) {
  final out = Uint64List(1), detail = Uint64List(1);
  final flags = _parseFlags(heaps: heaps, spans: spans);
  final status = lwParse(file.address, file.length, flags, out.address, detail.address);
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return NativeDoc._adopt(out[0]);
}

NativeDoc parseTypesNative(Uint8List bytes, TypeFrame frame, {int at = 0, int count = 0}) {
  final out = Uint64List(1), detail = Uint64List(1);
  final status = lwParseTypes(bytes.address, bytes.length, frame.index, at, count, out.address, detail.address);
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return NativeDoc._adopt(out[0]);
}

Uint8List encodeTypeNative(
  int code, {
  int flags = 0,
  int value = 0,
  List<int> words = const [],
  List<String> texts = const [],
  String? label,
  List<int> trailer = const [],
}) {
  final spec = Uint32List(typeSpecWords)
    ..setAll(0, [code, flags, value, words.length, texts.length, label == null ? 0 : 1, trailer.length]);
  final blob = BytesBuilder(copy: false);
  for (final text in [...texts, ?label]) {
    blob
      ..addByte(text.length)
      ..add(text.codeUnits);
  }
  blob.add(trailer);
  final blobBytes = blob.takeBytes(), wordList = Uint32List.fromList(words);
  final out = Uint64List(1), detail = Uint64List(1);
  final status = lwEncodeType(
    spec.address,
    wordList.address,
    blobBytes.address,
    blobBytes.length,
    out.address,
    detail.address,
  );
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return _adoptBytes(out[0]);
}

Uint8List editTypePoolNative(
  Uint8List pool,
  TypeEdit edit, {
  int index = 0,
  Uint8List? descriptor,
  List<int> indices = const [],
}) {
  final given = descriptor ?? Uint8List(0), indexList = Uint32List.fromList(indices);
  final out = Uint64List(1), detail = Uint64List(1);
  final status = lwEditTypes(
    pool.address,
    pool.length,
    edit.index,
    index,
    given.address,
    given.length,
    indexList.address,
    indexList.length,
    out.address,
    detail.address,
  );
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return _adoptBytes(out[0]);
}

typedef BlockCheck = ({BlockLayout layout, BlockFault fault, int faultAt, int end, int undecoded});

BlockCheck checkBlockNative(int tag, Uint8List body, {int? version}) {
  final out = Uint32List(blockCheckWords);
  final flags = version == null ? 0 : CheckFlag.versioned;
  final status = lwCheckBlock(tag, body.address, body.length, version ?? 0, flags, out.address);
  if (status != NativeStatus.ok.index) _fail(status, 0);
  return (
    layout: BlockLayout.of(out[0]),
    fault: BlockFault.of(out[1]),
    faultAt: out[2],
    end: out[3],
    undecoded: out[4],
  );
}

typedef ImageAccounting = ({
  BlockLayout layout,
  BlockFault fault,
  int modelBytes,
  int copiedBytes,
  int chunkCount,
  int crcVerified,
  int compressedContentBytes,
  int inflatedContentBytes,
});

ImageAccounting accountImageNative(int tag, Uint8List body) {
  final out = Uint32List(imageAccountingWords);
  final status = lwAccountImage(tag, body.address, body.length, out.address);
  if (status != NativeStatus.ok.index) _fail(status, 0);
  return (
    layout: BlockLayout.of(out[0]),
    fault: BlockFault.of(out[1]),
    modelBytes: out[2],
    copiedBytes: out[3],
    chunkCount: out[4],
    crcVerified: out[5],
    compressedContentBytes: out[6],
    inflatedContentBytes: out[7],
  );
}

Uint64List accountNative(Uint8List file) {
  final out = Uint64List(AccountKey.values.length), detail = Uint64List(1);
  final status = lwAccount(file.address, file.length, out.address, detail.address);
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return out;
}

Uint8List _adoptBytes(int address) {
  final block = Pointer<Uint64>.fromAddress(address);
  return Uint8List.sublistView(block.cast<Uint8>().asTypedList(block.value, finalizer: _free), blockSizeBytes);
}

NativeDoc parseLooseNative(List<LooseSection> loose, {required bool heaps, bool spans = false}) {
  final file = BytesBuilder(copy: false), inflated = BytesBuilder(copy: false);
  final rows = Uint32List(loose.length * looseSectionWords);
  for (final (i, section) in loose.indexed) {
    final storedAt = file.length;
    file.add(section.stored);
    final bodyAt = section.compressed ? inflated.length : storedAt;
    if (section.compressed) inflated.add(section.bytes);
    rows.setRange(i * looseSectionWords, (i + 1) * looseSectionWords, [
      section.tag,
      section.index,
      section.secRel,
      storedAt,
      section.stored.length,
      bodyAt,
      section.bytes.length,
      section.compressed ? 1 : 0,
    ]);
  }
  final fileBytes = file.takeBytes(), inflatedBytes = inflated.takeBytes();
  final out = Uint64List(1), detail = Uint64List(1);
  final status = lwParseSections(
    fileBytes.address,
    fileBytes.length,
    inflatedBytes.address,
    inflatedBytes.length,
    rows.address,
    loose.length,
    _parseFlags(heaps: heaps, spans: spans),
    out.address,
    detail.address,
  );
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return NativeDoc._adopt(out[0]);
}

Uint8List emitNative(
  NativeDoc doc, {
  required Map<int, Uint8List> stored,
  required Map<int, Uint8List> inflated,
  required bool realign,
}) {
  final block = doc._block;
  if (block == null) throw StateError('the document was disposed');
  if (doc.tables.container.length == 0) throw StateError('the document was built without a file to write into');
  final edits = Uint32List((stored.length + inflated.length) * editWords);
  final payloads = BytesBuilder(copy: false);
  var edit = 0;
  for (final (payloadBySecRel, flags) in [(stored, 0), (inflated, EditFlag.deflate)]) {
    for (final MapEntry(key: secRel, value: payload) in payloadBySecRel.entries) {
      edits.setRange(edit, edit + editWords, [secRel, payload.length, flags]);
      edit += editWords;
      payloads.add(payload);
    }
  }
  final payloadBytes = payloads.takeBytes();
  final out = Uint64List(1), detail = Uint64List(1);
  final status = lwEmit(
    block.pointer.cast(),
    edits.address,
    edits.length ~/ editWords,
    payloadBytes.address,
    payloadBytes.length,
    realign ? EmitFlag.realign : 0,
    out.address,
    detail.address,
  );
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return _adoptBytes(out[0]);
}
