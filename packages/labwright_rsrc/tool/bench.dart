import 'dart:io';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import '../test/corpus.dart';

const _passes = 2;
const _megabyte = 1 << 20;

int touch(LwDoc doc) {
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

  for (final (root, paint) in [
    (doc.vi?.frontPanel.root, doc.vi?.frontPanel.paint),
    (doc.vi?.blockDiagram.root, doc.vi?.blockDiagram.paint),
  ]) {
    if (root == null) continue;
    object(root);
    for (final p in paint!) {
      sum += p.object.oid + p.flags.bits;
    }
  }
  return sum;
}

void main(List<String> args) {
  final walk = !args.contains('parse');
  final files = [
    for (final path in corpusViFiles())
      (bytes: File(path).readAsBytesSync(), source: path.endsWith('.png') ? LwDocSource.snippet : LwDocSource.rsrc),
  ];
  for (var pass = 1; pass <= _passes; pass++) {
    final clock = Stopwatch()..start();
    var parsed = 0, sum = 0;
    for (final (:bytes, :source) in files) {
      try {
        final document = LwDocument.parse(bytes, source: source);
        if (walk) sum += touch(document.doc);
        document.release();
        parsed++;
      } on LwException {
        continue;
      }
    }
    stdout.writeln(
      '${walk ? 'parse+walk' : 'parse'} pass $pass: files ${files.length} parsed $parsed '
      'in ${(clock.elapsedMicroseconds / 1e6).toStringAsFixed(2)} s, peak RSS ${ProcessInfo.maxRss ~/ _megabyte} MB, checksum $sum',
    );
  }
}
