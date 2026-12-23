import 'dart:io';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import '../test/corpus.dart';

const _passes = 2;
const _megabyte = 1 << 20;

int touch(LwDocument doc) {
  var sum = 0;
  final objects = doc.objects;
  for (var i = 0; i < objects.length; i++) {
    sum += objects.oid(i) + objects.boundsLeft(i) + objects.label(i).len;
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
  final constants = doc.constants;
  for (var i = 0; i < constants.length; i++) {
    sum += constants.kind(i).value + constants.integer(i);
  }
  final controls = doc.controls;
  for (var i = 0; i < controls.length; i++) {
    sum += controls.object(i) + controls.type(i);
  }
  final draws = doc.draws;
  for (var i = 0; i < draws.length; i++) {
    sum += draws.object(i) + draws.flags(i).bits;
  }
  return sum;
}

int touchObjects(LwDocument doc) {
  var sum = 0;
  final objects = doc.objects;
  for (var i = 0; i < objects.length; i++) {
    sum += objects.oid(i) + objects.boundsLeft(i) + objects.label(i).len;
  }
  return sum;
}

void main(List<String> args) {
  final objectsOnly = args.contains('objects');
  final touching = objectsOnly || args.contains('touch');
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
        final doc = path.toLowerCase().endsWith('.png') ? LwDocument.parsePng(bytes) : LwDocument.parse(bytes);
        parsed++;
        if (touching) {
          sum += objectsOnly ? touchObjects(doc) : touch(doc);
        }
        doc.dispose();
      } on LwException {
        work.stop();
        continue;
      }
      work.stop();
    }
    stdout.writeln(
      '${objectsOnly
          ? 'parse+objects'
          : touching
          ? 'parse+touch'
          : 'parse'} pass $pass: files ${files.length} parsed $parsed '
      'work ${(work.elapsedMicroseconds / 1e6).toStringAsFixed(2)} s wall ${(wall.elapsedMicroseconds / 1e6).toStringAsFixed(2)} s '
      'peak RSS ${ProcessInfo.maxRss ~/ _megabyte} MB checksum $sum',
    );
  }
}
