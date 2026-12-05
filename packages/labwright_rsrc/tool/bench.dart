import 'dart:io';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import '../test/corpus.dart';

const _passes = 2;
const _megabyte = 1 << 20;

int touch(RsrcDocument doc) {
  var sum = 0;
  final objects = doc.objects;
  for (var i = 0; i < objects.length; i++) {
    sum += objects.oid(i) + objects.left(i) + objects.label(i).len;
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
    sum += nodes.kind(i) + nodes.terminalsCount(i);
  }
  final constants = doc.constants;
  for (var i = 0; i < constants.length; i++) {
    sum += constants.kind(i) + constants.integer(i);
  }
  final controls = doc.controls;
  for (var i = 0; i < controls.length; i++) {
    sum += controls.object(i) + controls.type(i);
  }
  final draws = doc.draws;
  for (var i = 0; i < draws.length; i++) {
    sum += draws.object(i) + draws.flags(i);
  }
  return sum;
}

int touchObjects(RsrcDocument doc) {
  var sum = 0;
  final objects = doc.objects;
  for (var i = 0; i < objects.length; i++) {
    sum += objects.oid(i) + objects.left(i) + objects.label(i).len;
  }
  return sum;
}

int touchHandles(RsrcDocument doc) {
  var sum = 0;
  final objects = doc.objects;
  for (var i = 0; i < objects.length; i++) {
    final o = objects[i];
    sum += o.oid + o.left + o.label.len;
  }
  final wires = doc.wires;
  for (var i = 0; i < wires.length; i++) {
    final w = wires[i];
    sum += w.object + w.segmentsCount;
  }
  final segments = doc.wireSegments;
  for (var i = 0; i < segments.length; i++) {
    final s = segments[i];
    sum += s.fromX + s.toY;
  }
  final terminals = doc.terminals;
  for (var i = 0; i < terminals.length; i++) {
    final t = terminals[i];
    sum += t.attachX + t.node;
  }
  final nodes = doc.nodes;
  for (var i = 0; i < nodes.length; i++) {
    final n = nodes[i];
    sum += n.kind.value + n.terminalsCount;
  }
  final constants = doc.constants;
  for (var i = 0; i < constants.length; i++) {
    final c = constants[i];
    sum += c.kind.value + c.integer;
  }
  final controls = doc.controls;
  for (var i = 0; i < controls.length; i++) {
    final c = controls[i];
    sum += c.object + c.type;
  }
  final draws = doc.draws;
  for (var i = 0; i < draws.length; i++) {
    final d = draws[i];
    sum += d.object + d.flags.bits;
  }
  return sum;
}

void main(List<String> args) {
  final handles = args.contains('handles');
  final objectsOnly = args.contains('objects');
  final touching = handles || objectsOnly || args.contains('touch');
  final files = corpusViFiles();
  for (var pass = 1; pass <= _passes; pass++) {
    final wall = Stopwatch()..start();
    final work = Stopwatch();
    var parsed = 0;
    var sum = 0;
    for (final path in files) {
      final bytes = File(path).readAsBytesSync();
      work.start();
      try {
        final doc = RsrcDocument.parse(bytes);
        parsed++;
        if (touching) {
          sum += handles
              ? touchHandles(doc)
              : objectsOnly
              ? touchObjects(doc)
              : touch(doc);
        }
        doc.dispose();
      } on RsrcException {
        work.stop();
        continue;
      }
      work.stop();
    }
    stdout.writeln(
      '${objectsOnly
          ? 'parse+objects'
          : handles
          ? 'parse+touch by handles'
          : touching
          ? 'parse+touch'
          : 'parse'} pass $pass: files ${files.length} parsed $parsed '
      'work ${(work.elapsedMicroseconds / 1e6).toStringAsFixed(2)} s wall ${(wall.elapsedMicroseconds / 1e6).toStringAsFixed(2)} s '
      'peak RSS ${ProcessInfo.maxRss ~/ _megabyte} MB checksum $sum',
    );
  }
}
