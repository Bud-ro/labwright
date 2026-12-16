import 'dart:typed_data';

import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';
import 'row_values.dart';

typedef ByteRange = ({
  int start,
  int len,
  Grade grade,
  int extent,
  LwUndecodedWhy? why,
});

typedef SectionTally = ({
  int section,
  int bytes,
  int undecoded,
  int located,
  int classed,
  int roleUnknown,
  int faults,
});

const int _lengthWord = 4;
const int _tableShift = 48;
const int _fieldShift = 32;

int _targetKey(int table, int row, int field) =>
    table << _tableShift | field << _fieldShift | row;

int _rowKey(LwTable table, int row) => _targetKey(table.index, row, 0);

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

  late final Map<int, int> _byTarget = () {
    final extents = doc.extents;
    final map = <int, int>{};
    for (var e = extents.length - 1; e >= 0; e--) {
      final table = extents.table(e);
      if (table == null) continue;
      map[_targetKey(table.index, extents.row(e), extents.fieldIndex(e))] = e;
    }
    return map;
  }();

  int extentOf(LwTable table, int row, [int field = lwNoField]) =>
      _byTarget[_targetKey(table.index, row, field)] ?? -1;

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

  late final List<({int start, int end})> bodies = [
    for (var s = 0; s < doc.sections.length; s++)
      switch (extentOf(LwTable.sections, s)) {
        -1 => (start: 0, end: 0),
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

  late final Map<int, int> _bySpan = () {
    final extents = doc.extents;
    final map = <int, int>{};
    final rowsCache = <LwTable, LwRows>{};
    for (var e = 0; e < extents.length; e++) {
      final field = extents.fieldIndex(e);
      final table = extents.table(e);
      if (field == lwNoField || table == null) continue;
      final f = lwDescribeTable(table).fields[field];
      if (f.type != LwFieldType.text &&
          f.type != LwFieldType.span &&
          f.type != LwFieldType.undecoded &&
          f.type != LwFieldType.classed) {
        continue;
      }
      final rows = rowsCache[table] ??= doc.rowsOf(table);
      final data = ByteData.sublistView(rows.rowBytes);
      final at = extents.row(e) * table.rowSize + f.offset;
      final span = LwSpan.of(
        data.getUint32(at, Endian.host),
        data.getUint32(at + _lengthWord, Endian.host),
      );
      if (!span.isEmpty) map.putIfAbsent(span.bits, () => e);
    }
    return map;
  }();

  int extentOfSpan(LwSpan span) => _bySpan[span.bits] ?? -1;

  int findText(String query, int after) {
    final q = query.toLowerCase();
    final hits = [
      for (final MapEntry(:key, value: e) in _bySpan.entries)
        if (lwDescribeTable(
                  doc.extents.table(e)!,
                ).fields[doc.extents.fieldIndex(e)].type ==
                LwFieldType.text &&
            doc.text(LwSpan(key)).toLowerCase().contains(q))
          e,
    ]..sort((a, b) => starts[a].compareTo(starts[b]));
    if (hits.isEmpty) return -1;
    return hits.firstWhere((e) => starts[e] > after, orElse: () => hits.first);
  }

  late final Int32List recordParents = () {
    final records = doc.records;
    final parents = Int32List(records.length);
    final open = <int>[];
    for (var r = 0; r < records.length; r++) {
      while (open.isNotEmpty && records.end(open.last) <= r) {
        open.removeLast();
      }
      parents[r] = open.isEmpty ? -1 : open.last;
      open.add(r);
    }
    return parents;
  }();

  late final Map<int, LwUndecodedWhy> _undecodedRows = {
    for (var u = 0; u < doc.undecodedRanges.length; u++)
      if (doc.undecodedRanges.table(u) case final t?)
        _rowKey(t, doc.undecodedRanges.row(u)): doc.undecodedRanges.why(u),
  };

  LwUndecodedWhy? undecodedWhy(LwTable table, int row) =>
      _undecodedRows[_rowKey(table, row)];

  late final Map<int, int> objectOfRecord = {
    for (var o = 0; o < doc.objects.length; o++) doc.objects.record(o): o,
  };

  late final List<ByteRange> ranges = _ranges();

  int _extentAt(int at, int len) {
    for (var e = innermost(at); e >= 0; e = parents[e]) {
      if (starts[e] == at && ends[e] == at + len) return e;
    }
    return innermost(at);
  }

  List<ByteRange> _ranges() {
    final extents = doc.extents;
    final undecoded = doc.undecodedRanges;
    final out = <ByteRange>[
      for (var u = 0; u < undecoded.length; u++)
        (
          start: undecoded.at(u),
          len: undecoded.len(u),
          grade: Grade.undecoded,
          extent: _extentAt(undecoded.at(u), undecoded.len(u)),
          why: undecoded.why(u),
        ),
    ];
    final rowsCache = <LwTable, LwRows>{};
    for (var e = 0; e < extents.length; e++) {
      final field = extents.fieldIndex(e);
      if (field == lwNoField || ends[e] == starts[e]) continue;
      final table = extents.table(e);
      if (table == null) continue;
      final info = lwDescribeTable(table);
      if (field >= info.fields.length) continue;
      final f = info.fields[field];
      final rows = rowsCache[table] ??= doc.rowsOf(table);
      final row = extents.row(e);
      final type = f.selector == null
          ? f.type
          : (caseOf(rows, row, f).chosen?.type ?? f.type);
      final grade = switch (type) {
        LwFieldType.undecoded => null,
        LwFieldType.classed => Grade.classed,
        _ when f.flags.has(LwFieldFlags.roleUnknown) => Grade.roleUnknown,
        _ => null,
      };
      if (grade != null) {
        out.add((
          start: starts[e],
          len: ends[e] - starts[e],
          grade: grade,
          extent: e,
          why: null,
        ));
      }
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  int nextRange(int after, Grade grade) {
    var first = -1;
    for (var i = 0; i < ranges.length; i++) {
      if (ranges[i].grade != grade) continue;
      if (ranges[i].start > after) return i;
      if (first < 0) first = i;
    }
    return first;
  }

  late final List<SectionTally> tallies = _tallies();

  List<SectionTally> _tallies() {
    final located = List<int>.filled(bodies.length, 0);
    final classed = List<int>.filled(bodies.length, 0);
    final roleUnknown = List<int>.filled(bodies.length, 0);
    for (final r in ranges) {
      final s = sectionAt(r.start);
      if (s < 0) continue;
      switch (r.grade) {
        case Grade.undecoded:
          located[s] += r.len;
        case Grade.classed:
          classed[s] += r.len;
        case Grade.roleUnknown:
          roleUnknown[s] += r.len;
        case _:
      }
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
          classed: classed[coverage.section(c)],
          roleUnknown: roleUnknown[coverage.section(c)],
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

  String? storedPlace(int at) {
    final s = sectionAt(at);
    if (s < 0 || s >= doc.coverages.length) return null;
    if (doc.sections.compressed(s)) return null;
    final k = at - bodies[s].start;
    return '0x${(doc.coverages.storedAt(s) + k).toRadixString(16)}';
  }
}
