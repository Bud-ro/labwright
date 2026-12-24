import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';

typedef ByteRange = ({int start, int len, int extent});

typedef SectionTally = ({
  int section,
  int bytes,
  int undecoded,
  int located,
  int faults,
});

const int _lengthWord = 4;

final Expando<DocumentMap> _maps = Expando();

final class DocumentMap {
  DocumentMap._(this.doc, this.image, this.starts, this.ends, this.parents);

  factory DocumentMap.of(LwDocument doc) => _maps[doc] ??= _build(doc);

  final LwDocument doc;
  final Uint8List image;
  final Int32List starts;
  final Int32List ends;
  final Int32List parents;

  static DocumentMap _build(LwDocument doc) {
    final extents = doc.extents;
    final n = extents.length;
    final starts = Int32List(n), ends = Int32List(n), parents = Int32List(n);
    final open = <int>[];
    for (var e = 0; e < n; e++) {
      final at = extents.at(e);
      starts[e] = at;
      ends[e] = at + extents.len(e);
      while (open.isNotEmpty && at >= ends[open.last]) {
        open.removeLast();
      }
      parents[e] = open.isEmpty ? -1 : open.last;
      open.add(e);
    }
    return DocumentMap._(doc, doc.inflatedImage(), starts, ends, parents);
  }

  int innermost(int at) {
    var lo = 0, hi = starts.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      starts[mid] <= at ? lo = mid + 1 : hi = mid;
    }
    var e = lo - 1;
    while (e >= 0 && ends[e] <= at) {
      e = parents[e];
    }
    return e;
  }

  List<int> chain(int extent) {
    final out = <int>[];
    for (var e = extent; e >= 0; e = parents[e]) {
      out.add(e);
    }
    return out.reversed.toList();
  }

  int rowExtent(int extent) {
    var e = extent;
    while (e >= 0 && doc.extents.fieldIndex(e) != lwNoField) {
      e = parents[e];
    }
    return e;
  }

  late final List<({int start, int end})> bodies = [
    for (var s = 0; s < doc.sections.length; s++)
      switch (doc.extentOf(LwTable.sections, s)) {
        lwNone => (start: 0, end: 0),
        final e => (start: starts[e] + _lengthWord, end: ends[e]),
      },
  ];

  late final List<int> _sectionsByStart = [
    for (var s = 0; s < bodies.length; s++) s,
  ]..sort((a, b) => bodies[a].start.compareTo(bodies[b].start));

  int sectionAt(int at) {
    for (final s in _sectionsByStart) {
      final body = bodies[s];
      if (at >= body.start && at < body.end) return s;
    }
    return -1;
  }

  late final List<ByteRange> ranges = [
    for (var u = 0; u < doc.undecodedRanges.length; u++)
      (
        start: doc.undecodedRanges.at(u),
        len: doc.undecodedRanges.len(u),
        extent: _extentAt(
          doc.undecodedRanges.at(u),
          doc.undecodedRanges.len(u),
        ),
      ),
  ]..sort((a, b) => a.start.compareTo(b.start));

  int _extentAt(int at, int len) {
    for (var e = innermost(at); e >= 0; e = parents[e]) {
      if (starts[e] == at && ends[e] == at + len) return e;
    }
    return innermost(at);
  }

  int nextRange(int after) {
    for (var i = 0; i < ranges.length; i++) {
      if (ranges[i].start > after) return i;
    }
    return ranges.isEmpty ? -1 : 0;
  }

  late final List<SectionTally> tallies = _tallies();

  List<SectionTally> _tallies() {
    final located = List<int>.filled(bodies.length, 0);
    for (final r in ranges) {
      final s = sectionAt(r.start);
      if (s >= 0) located[s] += r.len;
    }
    final faults = List<int>.filled(bodies.length, 0);
    for (var f = 0; f < doc.faults.length; f++) {
      faults[doc.faults.section(f)]++;
    }
    final coverage = doc.coverages;
    return [
      for (var c = 0; c < coverage.length; c++)
        (
          section: coverage.section(c),
          bytes: coverage.inflatedLen(c),
          undecoded: coverage.undecoded(c),
          located: located[coverage.section(c)],
          faults: faults[coverage.section(c)],
        ),
    ];
  }

  String sectionLabel(int section) {
    final s = doc.sections;
    final tag = doc.sectionTag(section);
    final name = s.name(section);
    return '\'$tag\' ${s.id(section)}${name.isEmpty ? '' : ' "${doc.text(name)}"'}';
  }

  String rowLabel(int extent) {
    final table = doc.extents.table(extent)!;
    final row = doc.extents.row(extent);
    return switch (table) {
      LwTable.file => 'file \'${doc.fileKind()}\'',
      LwTable.sections => 'section ${sectionLabel(row)}',
      _ => '${table.name} #$row',
    };
  }

  String? storedPlace(int at) {
    final s = sectionAt(at);
    if (s < 0 || s >= doc.coverages.length) return null;
    if (doc.sections.compressed(s)) return null;
    final k = at - bodies[s].start;
    return '0x${(doc.coverages.storedAt(s) + k).toRadixString(16)}';
  }
}
