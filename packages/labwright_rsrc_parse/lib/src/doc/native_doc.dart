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

DocTables parseNative(Uint8List file, {required bool heaps}) {
  final out = Uint64List(1), detail = Uint64List(1);
  final status = lwParse(file.address, file.length, heaps ? ParseFlag.heaps : 0, out.address, detail.address);
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return bindTables(file, Pointer.fromAddress(out[0]));
}

DocTables parseLooseNative(List<LooseSection> loose, {required bool heaps}) {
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
    heaps ? ParseFlag.heaps : 0,
    out.address,
    detail.address,
  );
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  return bindTables(fileBytes, Pointer.fromAddress(out[0]));
}

Uint8List emitNative(
  DocTables tables, {
  required Map<int, Uint8List> stored,
  required Map<int, Uint8List> inflated,
  required bool realign,
}) {
  final owner = tables.owner;
  if (tables.container.length == 0 || owner is! NativeDoc) {
    throw StateError('the document was built without a file to write into');
  }
  final NativeDoc native = owner;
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
  final payloadBytes = payloads.takeBytes(), file = tables.file;
  final out = Uint64List(1), outLength = Uint64List(1), detail = Uint64List(1);
  final status = lwEmit(
    native.pointer,
    file.address,
    file.length,
    edits.address,
    edits.length ~/ editWords,
    payloadBytes.address,
    payloadBytes.length,
    realign ? EmitFlag.realign : 0,
    out.address,
    outLength.address,
    detail.address,
  );
  if (status != NativeStatus.ok.index) _fail(status, detail[0]);
  final free = Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(lwBytesFree);
  return Pointer<Uint8>.fromAddress(out[0]).asTypedList(outLength[0], finalizer: free.cast());
}
