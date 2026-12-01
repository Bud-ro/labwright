import 'dart:math';
import 'dart:typed_data';

import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';
import 'package:labwright_rsrc_parse/testing.dart';
import 'package:test/test.dart';

const _magic = [0x52, 0x53, 0x52, 0x43, 0x0d, 0x0a];

void _mustBeTotal(Uint8List b) {
  try {
    final s = parseVi(b);
    s
      ..describe()
      ..toJson();
    expect(s.blocks.length, lessThanOrEqualTo(100002));
  } on ViFormatException catch (_) {
  } catch (e, st) {
    fail('parseVi leaked ${e.runtimeType} on ${b.length} bytes: $e\n$st');
  }
}

void main() {
  test('parses header, block inventory, capability flags, and name; deterministic', () {
    final vi = parseVi(minimalViBytes(blocks: const ['CONP', 'BDHb', 'vers']));
    expect((vi.isVi, vi.creator, vi.formatVersion, vi.name), (true, 'LBVW', 3, 'demo.vi'));
    expect(vi.blocks, ['CONP', 'BDHb', 'vers']);
    expect((vi.hasConnectorPane, vi.hasBlockDiagram, vi.hasFrontPanel, vi.hasSubViLinks), (true, true, false, false));

    final full = minimalViBytes(blocks: const ['FPHb', 'BDHb', 'CONP', 'LIvi'], name: 'top.vi');
    final v2 = parseVi(full);
    expect((v2.hasFrontPanel, v2.hasSubViLinks), (true, true));
    expect(v2.describe(), contains('sub-VI links'));
    expect(parseVi(full).toJson(), parseVi(full).toJson(), reason: 'deterministic for a given input');
  });

  test('rejects non-RSRC and truncated files', () {
    expect(() => parseVi(Uint8List(64)), throwsA(isA<ViFormatException>()));
    expect(() => parseVi(Uint8List.fromList(_magic)), throwsA(isA<ViFormatException>()));
  });

  test('arbitrary random bytes (0..4KB) never crash the parser', () {
    final rng = Random(99);
    for (var i = 0; i < 20000; i++) {
      final n = rng.nextInt(i < 200 ? 40 : 4096);
      _mustBeTotal(Uint8List.fromList([for (var j = 0; j < n; j++) rng.nextInt(256)]));
    }
  });

  test('random bytes that start with the RSRC magic never crash', () {
    final rng = Random(5);
    for (var i = 0; i < 20000; i++) {
      final b = Uint8List(6 + rng.nextInt(2048));
      b.setRange(0, 6, _magic);
      for (var j = 6; j < b.length; j++) {
        b[j] = rng.nextInt(256);
      }
      _mustBeTotal(b);
    }
  });

  test('bit-flips and random u32 overwrites of a valid VI fail cleanly', () {
    final valid = minimalViBytes(blocks: const ['CONP', 'BDHb', 'vers']);
    final rng = Random(7);
    for (var i = 0; i < 20000; i++) {
      final b = Uint8List.fromList(valid);
      final muts = 1 + rng.nextInt(6);
      for (var m = 0; m < muts; m++) {
        if (rng.nextBool() && b.length >= 4) {
          ByteData.sublistView(b).setUint32(rng.nextInt(b.length - 3), rng.nextInt(0xFFFFFFFF));
        } else {
          b[rng.nextInt(b.length)] = rng.nextInt(256);
        }
      }
      _mustBeTotal(b);
    }
  });

  test('extreme structural fields (huge offsets/counts) fail cleanly', () {
    final rng = Random(11);
    const extremes = [0, 1, 2, 0x20, 0x7f, 0x80, 0xffff, 0x7fffffff, 0xfffffffe, 0xffffffff];
    for (var i = 0; i < 20000; i++) {
      final b = Uint8List.fromList(minimalViBytes(blocks: const ['CONP', 'BDHb', 'vers']));
      final view = ByteData.sublistView(b);
      view.setUint32(16, extremes[rng.nextInt(extremes.length)]);
      for (var k = 0; k < 3; k++) {
        final at = rng.nextInt(b.length ~/ 4) * 4;
        if (at + 4 <= b.length) view.setUint32(at, extremes[rng.nextInt(extremes.length)]);
      }
      _mustBeTotal(b);
    }
  });

  test('valid VI with many blocks + megabytes of trailing garbage stays total + fast', () {
    final rng = Random(13);
    final base = minimalViBytes(blocks: [for (var i = 0; i < 5000; i++) 'B${(i % 100).toString().padLeft(3, '0')}']);
    final big =
        (BytesBuilder()
              ..add(base)
              ..add(Uint8List.fromList([for (var i = 0; i < 2 * 1024 * 1024; i++) rng.nextInt(256)])))
            .toBytes();
    final sw = Stopwatch()..start();
    _mustBeTotal(big);
    expect(sw.elapsedMilliseconds, lessThan(2000), reason: 'parser should not hang on big files');
  });

  test('a block list whose entries share one descriptor run is refused, not expanded', () {
    const entries = 1000, descriptors = 1000, infoAt = 40, blockListRel = 0x34;
    const descriptorsAt = blockListRel + 4 + entries * 12 + 8;
    final file = Uint8List(infoAt + descriptorsAt + descriptors * 20);
    final view = ByteData.sublistView(file);
    file.setRange(0, 6, 'RSRC\r\n'.codeUnits);
    view
      ..setUint32(16, infoAt)
      ..setUint32(20, file.length - infoAt)
      ..setUint32(24, 32)
      ..setUint32(28, 8)
      ..setUint32(infoAt + 0x2c, blockListRel)
      ..setUint32(infoAt + blockListRel, entries - 1);
    file.setRange(infoAt, infoAt + 32, file);
    for (var i = 0; i < entries; i++) {
      final at = infoAt + blockListRel + 4 + i * 12;
      file.setRange(at, at + 4, 'vers'.codeUnits);
      view
        ..setUint32(at + 4, descriptors - 1)
        ..setUint32(at + 8, descriptorsAt - blockListRel - 8);
    }
    for (var i = 0; i < descriptors; i++) {
      view.setUint32(infoAt + descriptorsAt + i * 20 + 16, 0xFFFFFFFF);
    }
    expect(() => readViSections(file), throwsA(isA<ViFormatException>()));
    expect(ViInfoArea.parse(Uint8List.sublistView(file, infoAt)).descriptors, isEmpty);
  });

  test('every truncation of a valid VI fails cleanly', () {
    final valid = minimalViBytes(blocks: const ['CONP', 'BDHb', 'vers']);
    for (var cut = 0; cut <= valid.length; cut++) {
      _mustBeTotal(Uint8List.sublistView(valid, 0, cut));
    }
  });
}
