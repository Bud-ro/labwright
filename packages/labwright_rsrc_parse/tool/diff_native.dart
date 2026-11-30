import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/src/generated/doc_native.dart';
import 'package:labwright_rsrc_parse/src/generated/doc_tables.dart';

import '../../../tool/corpus.dart';
import 'corpus_vis.dart';

const String _libraryFile = 'liblabwright_rsrc.so';
const String _mutationsFlag = '--mutations';
const String _seedFlag = '--seed';
const String _editEveryFlag = '--edit-every';
const String _onlyMutationsFlag = '--only-mutations';
const String _corpusFlag = '--corpus';
const String _noHeapsFlag = '--no-heaps';
const String _heapBodyKind = 'heap body';
const int _bdhbTag = 0x42444862;
const int _fphbTag = 0x46504862;
const List<int> _recordLeads = [
  0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x14, 0x19, 0x25, 0x56, //
  0x58, 0x7f, 0x80, 0xc4, 0xc5, 0xc6, 0xfb, 0xfd, 0xfe, 0xff,
];
const int _maxHeapChanges = 4;
const int _maxHeapFill = 8;
const int _maxHeapCopy = 64;
const int _cutHeapEvery = 5;
const int _defaultMutations = 4000;
const int _defaultSeed = 1;
const int _defaultEditEvery = 25;
const int _reportedDifferences = 20;
const int _headerSize = 32;
const int _infoOffsetAt = 16;
const int _wordSize = 4;
const int _bitsPerByte = 8;
const int _envelopeHeadSpan = 16;
const int _envelopeTailSpan = 8;
const int _nearEndSpan = 4096;
const int _growBy = 5;
const int _statusOk = 0;
const int _maxU32 = 0xffffffff;
const int _maxFlippedBits = 4;

typedef _Alloc = Pointer<Void> Function(int);
typedef _Free = void Function(Pointer<Void>);

final DynamicLibrary _process = DynamicLibrary.process();
final _Alloc _malloc = _process.lookupFunction<Pointer<Void> Function(Size), _Alloc>('malloc');
final _Free _free = _process.lookupFunction<Void Function(Pointer<Void>), _Free>('free');

final class _Buffer {
  _Buffer(this.length) : pointer = _malloc(length == 0 ? 1 : length).cast();

  factory _Buffer.of(List<int> bytes) => _Buffer(bytes.length)..view.setAll(0, bytes);

  final int length;
  final Pointer<Uint8> pointer;

  Uint8List get view => pointer.asTypedList(length);

  void release() => _free(pointer.cast());
}

typedef _Outcome = ({int status, int detail, Uint8List? block});

typedef _Edit = ({int secRel, Uint8List payload, bool deflate});

final class _Native {
  _Native(this.directory, this.flags) : _library = DynamicLibrary.open('$directory/$_libraryFile');

  final String directory;
  final int flags;
  final DynamicLibrary _library;
  final Stopwatch parsing = Stopwatch();
  final _Buffer _out = _Buffer(Uint64List.bytesPerElement);
  final _Buffer _detail = _Buffer(Uint64List.bytesPerElement);

  late final int Function(Pointer<Uint8>, int, int, Pointer<Uint64>, Pointer<Uint64>) _parse = _library
      .lookupFunction<
        Int32 Function(Pointer<Uint8>, Size, Uint32, Pointer<Uint64>, Pointer<Uint64>),
        int Function(Pointer<Uint8>, int, int, Pointer<Uint64>, Pointer<Uint64>)
      >('lw_parse');

  late final int Function(
    Pointer<Uint8>,
    int,
    Pointer<Uint8>,
    int,
    Pointer<Uint32>,
    int,
    int,
    Pointer<Uint64>,
    Pointer<Uint64>,
  )
  _parseSections = _library
      .lookupFunction<
        Int32 Function(
          Pointer<Uint8>,
          Size,
          Pointer<Uint8>,
          Size,
          Pointer<Uint32>,
          Size,
          Uint32,
          Pointer<Uint64>,
          Pointer<Uint64>,
        ),
        int Function(
          Pointer<Uint8>,
          int,
          Pointer<Uint8>,
          int,
          Pointer<Uint32>,
          int,
          int,
          Pointer<Uint64>,
          Pointer<Uint64>,
        )
      >('lw_parse_sections');

  late final int Function(
    Pointer<Uint8>,
    Pointer<Uint32>,
    int,
    Pointer<Uint8>,
    int,
    int,
    Pointer<Uint64>,
    Pointer<Uint64>,
  )
  _emit = _library
      .lookupFunction<
        Int32 Function(
          Pointer<Uint8>,
          Pointer<Uint32>,
          Size,
          Pointer<Uint8>,
          Size,
          Uint32,
          Pointer<Uint64>,
          Pointer<Uint64>,
        ),
        int Function(Pointer<Uint8>, Pointer<Uint32>, int, Pointer<Uint8>, int, int, Pointer<Uint64>, Pointer<Uint64>)
      >('lw_emit');

  late final void Function(Pointer<Void>) _release = _library
      .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('lw_free');

  _Outcome _take(int status) {
    final block = Pointer<Uint64>.fromAddress(_out.pointer.cast<Uint64>().value);
    final detail = _detail.pointer.cast<Uint64>().value;
    if (block == nullptr) return (status: status, detail: detail, block: null);
    final copy = Uint8List.fromList(block.cast<Uint8>().asTypedList(block.value));
    _release(block.cast());
    return (status: status, detail: detail, block: copy);
  }

  _Outcome parse(_Buffer file, int length) {
    parsing.start();
    final status = _parse(file.pointer, length, flags, _out.pointer.cast(), _detail.pointer.cast());
    parsing.stop();
    return _take(status);
  }

  _Outcome parseSections(Uint8List file, Uint8List inflated, Uint32List rows) {
    final fileBuffer = _Buffer.of(file), inflatedBuffer = _Buffer.of(inflated);
    final rowBuffer = _Buffer.of(Uint8List.sublistView(rows));
    final status = _parseSections(
      fileBuffer.pointer,
      file.length,
      inflatedBuffer.pointer,
      inflated.length,
      rowBuffer.pointer.cast(),
      rows.length ~/ looseSectionWords,
      flags,
      _out.pointer.cast(),
      _detail.pointer.cast(),
    );
    fileBuffer.release();
    inflatedBuffer.release();
    rowBuffer.release();
    return _take(status);
  }

  _Outcome emit(Uint8List doc, List<_Edit> edits, {required bool realign, int? payloadBytes}) {
    final docBuffer = _Buffer.of(doc);
    final words = Uint32List(edits.length * editWords);
    final payloads = BytesBuilder(copy: false);
    for (final (i, edit) in edits.indexed) {
      words.setRange(i * editWords, (i + 1) * editWords, [
        edit.secRel,
        edit.payload.length,
        edit.deflate ? EditFlag.deflate : 0,
      ]);
      payloads.add(edit.payload);
    }
    final editBuffer = _Buffer.of(Uint8List.sublistView(words)), payloadBuffer = _Buffer.of(payloads.takeBytes());
    final status = _emit(
      docBuffer.pointer,
      editBuffer.pointer.cast(),
      edits.length,
      payloadBuffer.pointer,
      payloadBytes ?? payloadBuffer.length,
      realign ? EmitFlag.realign : 0,
      _out.pointer.cast(),
      _detail.pointer.cast(),
    );
    docBuffer.release();
    editBuffer.release();
    payloadBuffer.release();
    return _take(status);
  }
}

bool _same(Uint8List? left, Uint8List? right) {
  if (left == null || right == null) return left == null && right == null;
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
  }
  return true;
}

Uint8List _emitted(Uint8List block) => Uint8List.sublistView(block, blockSizeBytes);

Uint8List _body(DocTables tables, int row) {
  final arena = tables.section.compressed[row] != 0 ? tables.inflated : tables.file;
  final at = tables.section.bodyAt[row];
  return Uint8List.sublistView(arena, at, at + tables.section.bodyLen[row]);
}

String _logical(DocTables tables) {
  final out = StringBuffer();
  final section = tables.section;
  for (var row = 0; row < section.length; row++) {
    final body = _body(tables, row);
    var hash = body.length;
    for (final byte in body) {
      hash = (hash * 31 + byte) & _maxU32;
    }
    out.writeln('${section.tag[row]} ${section.index[row]} ${section.space[row]} ${section.compressed[row]} $hash');
  }
  return out.toString();
}

final class _Differ {
  _Differ(this.reference, this.candidate);

  final _Native reference;
  final _Native candidate;
  final Map<String, int> checks = {};
  int differences = 0;
  int emittedEqualToFile = 0;
  int emittedUnedited = 0;
  int refused = 0;
  int compressedSections = 0;
  int heapObjects = 0;

  void _count(String check) => checks[check] = (checks[check] ?? 0) + 1;

  bool _agree(String check, String where, _Outcome left, _Outcome right, {bool bytes = true}) {
    _count(check);
    final same =
        left.status == right.status && left.detail == right.detail && (!bytes || _same(left.block, right.block));
    if (same) return true;
    differences++;
    if (differences <= _reportedDifferences) {
      stdout.writeln(
        'DIFFERENT $check $where: status ${left.status}/${right.status} detail ${left.detail}/${right.detail} '
        'block ${left.block?.length}/${right.block?.length}',
      );
    }
    return false;
  }

  _Outcome? parse(String check, String where, _Buffer file, int length) {
    final left = reference.parse(file, length), right = candidate.parse(file, length);
    if (!_agree(check, where, left, right)) return null;
    final doc = left.block;
    if (doc == null) {
      refused++;
    } else {
      compressedSections += bindTables(doc).section.compressed.where((flag) => flag != 0).length;
    }
    return left;
  }

  void emitUnedited(String check, String where, Uint8List doc, Uint8List? file) {
    for (final realign in [false, true]) {
      final left = reference.emit(doc, const [], realign: realign),
          right = candidate.emit(doc, const [], realign: realign);
      if (!_agree(check, where, left, right) || file == null || left.status != _statusOk) continue;
      emittedUnedited++;
      if (_same(_emitted(left.block!), file)) emittedEqualToFile++;
    }
  }

  void emitEdited(String where, Uint8List doc, List<_Edit> edits, {required bool realign, int? payloadBytes}) {
    final left = reference.emit(doc, edits, realign: realign, payloadBytes: payloadBytes);
    final right = candidate.emit(doc, edits, realign: realign, payloadBytes: payloadBytes);
    final deflates = edits.any((edit) => edit.deflate);
    if (!_agree('emit edited', where, left, right, bytes: !deflates) || left.status != _statusOk) return;
    final leftFile = _Buffer.of(_emitted(left.block!)), rightFile = _Buffer.of(_emitted(right.block!));
    final leftAgain = reference.parse(leftFile, leftFile.length),
        rightAgain = candidate.parse(rightFile, rightFile.length);
    leftFile.release();
    rightFile.release();
    _count('re-parse of edited emit');
    final same =
        leftAgain.status == _statusOk &&
        rightAgain.status == _statusOk &&
        _logical(bindTables(leftAgain.block!)) == _logical(bindTables(rightAgain.block!));
    if (same) return;
    differences++;
    if (differences <= _reportedDifferences) stdout.writeln('DIFFERENT re-parse of edited emit $where');
  }

  void edits(String where, Uint8List doc) {
    final tables = bindTables(doc);
    final own = tables.container.ownSections[0];
    if (own == 0) return;
    final section = tables.section;
    Uint8List stored(int row) =>
        Uint8List.sublistView(tables.file, section.storedAt[row], section.storedAt[row] + section.storedLen[row]);
    Uint8List grown(int row) => Uint8List.fromList([...stored(row), ...List.filled(_growBy, 0xa5)]);
    Uint8List shrunk(int row) => Uint8List.sublistView(stored(row), 0, section.storedLen[row] ~/ 2);
    Uint8List reversed(int row) => Uint8List.fromList(_body(tables, row).reversed.toList());
    final first = 0, middle = own ~/ 2, last = own - 1;
    var compressed = -1;
    for (var row = 0; row < own && compressed < 0; row++) {
      if (section.compressed[row] != 0) compressed = row;
    }
    for (final realign in [false, true]) {
      emitEdited(where, doc, [
        (secRel: section.secRel[first], payload: grown(first), deflate: false),
      ], realign: realign);
      emitEdited(where, doc, [
        (secRel: section.secRel[middle], payload: shrunk(middle), deflate: false),
      ], realign: realign);
      emitEdited(where, doc, [(secRel: section.secRel[last], payload: stored(last), deflate: false)], realign: realign);
      emitEdited(where, doc, [
        (secRel: section.secRel[middle], payload: reversed(middle), deflate: true),
      ], realign: realign);
      if (compressed >= 0) {
        emitEdited(where, doc, [
          (secRel: section.secRel[compressed], payload: reversed(compressed), deflate: true),
        ], realign: realign);
      }
      if (section.secRel[first] != section.secRel[last]) {
        emitEdited(where, doc, [
          (secRel: section.secRel[last], payload: grown(last), deflate: false),
          (secRel: section.secRel[first], payload: shrunk(first), deflate: true),
        ], realign: realign);
      }
    }
    final twice = (secRel: section.secRel[first], payload: grown(first), deflate: false);
    emitEdited(where, doc, [twice, twice], realign: true);
    emitEdited(where, doc, [(secRel: section.secRel[last] + 1, payload: grown(last), deflate: false)], realign: true);
    emitEdited(where, doc, [twice], realign: true, payloadBytes: twice.payload.length - 1);
  }

  void heapBody(String where, int tag, Uint8List body) {
    final rows = Uint32List.fromList([tag, 0, 0, 0, body.length, 0, body.length, 0]);
    final empty = Uint8List(0);
    final left = reference.parseSections(body, empty, rows), right = candidate.parseSections(body, empty, rows);
    if (_agree('parse of mutated heap body', where, left, right) && left.block != null) {
      heapObjects += bindTables(left.block!).object.length;
    }
  }

  void loose(String where, Uint8List doc) {
    final tables = bindTables(doc);
    final section = tables.section;
    final rows = Uint32List(section.length * looseSectionWords);
    for (var row = 0; row < section.length; row++) {
      rows.setRange(row * looseSectionWords, (row + 1) * looseSectionWords, [
        section.tag[row],
        section.index[row],
        section.secRel[row],
        section.storedAt[row],
        section.storedLen[row],
        section.bodyAt[row],
        section.bodyLen[row],
        section.compressed[row],
      ]);
    }
    final left = reference.parseSections(tables.file, tables.inflated, rows);
    final right = candidate.parseSections(tables.file, tables.inflated, rows);
    if (_agree('parse sections', where, left, right) && left.status == _statusOk) {
      emitUnedited('emit of loose sections', where, left.block!, null);
    }
    if (section.length == 0) return;
    const bodyLenWord = 6;
    rows[(section.length - 1) * looseSectionWords + bodyLenWord] = _maxU32;
    _agree(
      'parse sections out of range',
      where,
      reference.parseSections(tables.file, tables.inflated, rows),
      candidate.parseSections(tables.file, tables.inflated, rows),
    );
  }
}

int _be32(Uint8List bytes, int at) => ByteData.sublistView(bytes).getUint32(at);

final class _Mutator {
  _Mutator(this.random);

  final Random random;

  static const List<String> kinds = ['truncate', 'flip', 'header', 'info', 'info word', 'envelope', _heapBodyKind];

  Uint8List heapBody(Uint8List body, int round) {
    final data = Uint8List.fromList(body);
    if (data.isEmpty) return data;
    final changes = 1 + random.nextInt(_maxHeapChanges);
    for (var change = 0; change < changes; change++) {
      final at = random.nextInt(data.length);
      switch (random.nextInt(6)) {
        case 0:
          data[at] ^= 1 << random.nextInt(_bitsPerByte);
        case 1:
          data[at] = _recordLeads[random.nextInt(_recordLeads.length)];
        case 2:
          data[at] = random.nextInt(1 << _bitsPerByte);
        case 3:
          final run = min(data.length - at, 1 + random.nextInt(_maxHeapFill));
          data.fillRange(at, at + run, _recordLeads[random.nextInt(_recordLeads.length)]);
        case 4:
          final run = min(data.length - at, 1 + random.nextInt(_maxHeapCopy));
          final from = random.nextInt(data.length - run + 1);
          data.setRange(at, at + run, Uint8List.fromList(Uint8List.sublistView(data, from, from + run)));
        default:
          final run = min(data.length - at, _wordSize);
          for (var i = 0; i < run; i++) {
            data[at + i] = random.nextInt(1 << _bitsPerByte);
          }
      }
    }
    final cut = round % _cutHeapEvery == _cutHeapEvery - 1;
    return cut ? Uint8List.sublistView(data, 0, random.nextInt(data.length + 1)) : data;
  }

  int _within(int from, int to) => to <= from ? from : from + random.nextInt(to - from);

  void _flip(Uint8List bytes, int from, int to) {
    if (bytes.isEmpty) return;
    final bits = 1 + random.nextInt(_maxFlippedBits);
    for (var i = 0; i < bits; i++) {
      final at = _within(from, to).clamp(0, bytes.length - 1);
      bytes[at] ^= 1 << random.nextInt(_bitsPerByte);
    }
  }

  int mutate(String kind, Uint8List bytes, DocTables? tables) {
    final length = bytes.length;
    final infoAt = length >= _headerSize ? _be32(bytes, _infoOffsetAt).clamp(0, length) : 0;
    switch (kind) {
      case 'truncate':
        return switch (random.nextInt(3)) {
          0 => _within(max(0, length - _nearEndSpan), length),
          1 => _within(0, min(length, 2 * _headerSize)),
          _ => _within(0, length),
        };
      case 'flip':
        _flip(bytes, 0, length);
      case 'header':
        _flip(bytes, 0, min(length, _headerSize));
      case 'info':
        _flip(bytes, infoAt, length);
      case 'info word':
        if (length - infoAt < _wordSize) return length;
        final at = _within(infoAt, length - _wordSize + 1);
        final value = switch (random.nextInt(6)) {
          0 => 0,
          1 => _maxU32,
          2 => length,
          3 => length - infoAt,
          4 => random.nextInt(1 << 16),
          _ => random.nextInt(1 << 32),
        };
        ByteData.sublistView(bytes).setUint32(at, value);
      case 'envelope':
        final section = tables?.section;
        if (section == null || section.length == 0) {
          _flip(bytes, 0, length);
          return length;
        }
        final row = random.nextInt(section.length);
        final at = section.storedAt[row], end = at + section.storedLen[row];
        switch (random.nextInt(4)) {
          case 0:
            _flip(bytes, at - _wordSize, min(end, at + _envelopeHeadSpan));
          case 1:
            _flip(bytes, max(at, end - _envelopeTailSpan), end);
          case 2:
            if (end - at >= _wordSize) {
              final declared = _be32(bytes, at);
              final value = [0, declared + 1, declared - 1, declared * 2, _maxU32][random.nextInt(5)];
              ByteData.sublistView(bytes).setUint32(at, value & _maxU32);
            }
          default:
            _flip(bytes, at, end);
        }
    }
    return length;
  }
}

int _option(List<String> args, String flag, int fallback) {
  final at = args.indexOf(flag);
  return at < 0 ? fallback : int.parse(args[at + 1]);
}

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln(
      'usage: diff_native.dart <reference library directory> <candidate library directory> '
      '[$_mutationsFlag n] [$_seedFlag n] [$_editEveryFlag n] [$_onlyMutationsFlag] [$_corpusFlag directory] '
      '[$_noHeapsFlag]',
    );
    exit(2);
  }
  final flags = args.contains(_noHeapsFlag) ? 0 : ParseFlag.heaps;
  final differ = _Differ(_Native(args[0], flags), _Native(args[1], flags));
  final mutations = _option(args, _mutationsFlag, _defaultMutations);
  final editEvery = _option(args, _editEveryFlag, _defaultEditEvery);
  final onlyMutations = args.contains(_onlyMutationsFlag);
  final mutator = _Mutator(Random(_option(args, _seedFlag, _defaultSeed)));
  final corpusAt = args.indexOf(_corpusFlag);
  final files = listCorpusVis(corpusAt < 0 ? corpusVi : Directory(args[corpusAt + 1]));
  final every = max(1, files.length ~/ max(1, mutations ~/ _Mutator.kinds.length));
  final rounds = max(1, (mutations / ((files.length / every).ceil() * _Mutator.kinds.length)).ceil());
  var mutated = 0;
  for (final (i, file) in files.indexed) {
    final bytes = readCorpusVi(file);
    final buffer = _Buffer.of(bytes);
    final where = file.path;
    final mutates = mutations > 0 && i % every == 0;
    if (!onlyMutations || mutates) {
      final parsed = differ.parse('parse', where, buffer, bytes.length);
      final doc = parsed?.block;
      if (doc != null && !onlyMutations) {
        differ.emitUnedited('emit unedited', where, doc, bytes);
        if (i % editEvery == 0) {
          differ.edits(where, doc);
          differ.loose(where, doc);
        }
      }
      if (mutates) {
        final tables = doc == null ? null : bindTables(doc);
        final heaps = [
          if (tables != null)
            for (var row = 0; row < tables.section.length; row++)
              if ((tables.section.tag[row] == _bdhbTag || tables.section.tag[row] == _fphbTag) &&
                  tables.section.bodyLen[row] != 0)
                row,
        ];
        for (var round = 0; round < rounds; round++) {
          for (final kind in _Mutator.kinds) {
            mutated++;
            if (kind == _heapBodyKind && heaps.isNotEmpty) {
              final row = heaps[mutator.random.nextInt(heaps.length)];
              differ.heapBody(
                '$where #$mutated',
                tables!.section.tag[row],
                mutator.heapBody(_body(tables, row), round),
              );
              continue;
            }
            buffer.view.setAll(0, bytes);
            final length = mutator.mutate(kind == _heapBodyKind ? 'flip' : kind, buffer.view, tables);
            final damaged = differ.parse('parse mutated ($kind)', '$where #$mutated', buffer, length);
            final damagedDoc = damaged?.block;
            if (damagedDoc != null) {
              differ.emitUnedited('emit of mutated ($kind)', '$where #$mutated', damagedDoc, null);
            }
          }
        }
      }
    }
    buffer.release();
  }
  for (final MapEntry(key: check, value: count) in differ.checks.entries) {
    stdout.writeln('$count $check');
  }
  stdout.writeln(
    'files=${files.length} mutated=$mutated unedited_emits=${differ.emittedUnedited} '
    'equal_to_file=${differ.emittedEqualToFile} refused_parses=${differ.refused} '
    'compressed_sections=${differ.compressedSections} mutated_heap_objects=${differ.heapObjects} '
    'differences=${differ.differences} '
    'reference_parse_s=${(differ.reference.parsing.elapsedMicroseconds / 1e6).toStringAsFixed(3)} '
    'candidate_parse_s=${(differ.candidate.parsing.elapsedMicroseconds / 1e6).toStringAsFixed(3)}',
  );
  if (differ.differences != 0) exit(1);
}
