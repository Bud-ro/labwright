import 'dart:io';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart' as old;
import 'package:labwright_rsrc/next.dart';

import '../test/corpus.dart';

const _passes = 2;

int touchOld(old.LwDocument doc) {
  var sum = 0;
  final objects = doc.objects;
  for (var i = 0; i < objects.length; i++) {
    sum += objects.oid(i) + objects.boundsLeft(i);
  }
  final wires = doc.wires;
  for (var i = 0; i < wires.length; i++) {
    sum += wires.object(i) + wires.segmentsCount(i);
  }
  final segments = doc.wireSegments;
  for (var i = 0; i < segments.length; i++) {
    sum += segments.fromX(i) + segments.toY(i);
  }
  final terminals = doc.terminals;
  for (var i = 0; i < terminals.length; i++) {
    sum += terminals.attachX(i) + terminals.node(i);
  }
  final nodes = doc.nodes;
  for (var i = 0; i < nodes.length; i++) {
    sum += nodes.kind(i).value + nodes.terminalsCount(i);
  }
  final draws = doc.draws;
  for (var i = 0; i < draws.length; i++) {
    sum += draws.object(i) + draws.flags(i).bits;
  }
  return sum;
}

int touchNext(LwDoc doc) {
  var sum = 0;
  void object(LwObject o) {
    sum += o.oid + o.bounds.left;
    for (final f in o.rest) {
      if (f.value.object case final child?) object(child);
    }
    if (o.frame case final frame?) {
      frame.objects.forEach(object);
      frame.signals.forEach(object);
    }
    if (o.structure case final s?) s.frames.forEach(object);
    if (o.node case final node?) {
      sum += o.kind.index + node.terminals.length;
      node.terminals.forEach(object);
    }
    if (o.terminalHolder case final t?) sum += t.attach.h + (t.node?.oid ?? 0);
    if (o.wire case final wire?) {
      sum += wire.segments.length;
      for (final s in wire.segments) {
        sum += s.from.h + s.to.v;
      }
    }
  }

  for (final heap in [doc.frontPanel, doc.blockDiagram]) {
    if (heap == null) continue;
    object(heap.root);
    for (final p in heap.paint) {
      sum += p.object.oid + p.flags.bits;
    }
  }
  return sum;
}

/// Times parsing every corpus file with each library and walking what it gives of the panel and the diagram, or
/// with `parse` only parsing.
void main(List<String> args) {
  final walk = !args.contains('parse');
  final files = [
    for (final path in corpusViFiles()) (png: path.toLowerCase().endsWith('.png'), bytes: File(path).readAsBytesSync()),
  ];
  for (var pass = 1; pass <= _passes; pass++) {
    final (oldTime, oldParsed, oldSum) = _time(files, (file) {
      final doc = file.png ? old.LwDocument.parsePng(file.bytes) : old.LwDocument.parse(file.bytes);
      final sum = walk ? touchOld(doc) : 0;
      doc.dispose();
      return sum;
    });
    final (nextTime, nextParsed, nextSum) = _time(files, (file) {
      final document = LwDocument.parse(file.bytes);
      final sum = walk ? touchNext(document.doc) : 0;
      document.release();
      return sum;
    });
    stdout.writeln(
      'pass $pass: ${files.length} files; old parsed $oldParsed in ${_seconds(oldTime)} s (checksum $oldSum); '
      'next parsed $nextParsed in ${_seconds(nextTime)} s (checksum $nextSum)',
    );
  }
}

typedef _File = ({bool png, Uint8List bytes});

(Duration, int, int) _time(List<_File> files, int Function(_File file) work) {
  final clock = Stopwatch()..start();
  var parsed = 0, sum = 0;
  for (final file in files) {
    try {
      sum += work(file);
      parsed++;
    } on old.LwException {
      continue;
    } on LwException {
      continue;
    }
  }
  return (clock.elapsed, parsed, sum);
}

String _seconds(Duration d) => (d.inMicroseconds / 1e6).toStringAsFixed(2);
