import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';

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
      if (doc.extents.fieldIndex(e) == lwNoField) out.add(e);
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

  int sectionAt(int at) {
    for (var s = 0; s < bodies.length; s++) {
      if (at >= bodies[s].start && at < bodies[s].end) return s;
    }
    return -1;
  }

  int undecodedIn(int section) {
    final rows = doc.coverages.rowsBySection(section);
    return rows.count == 0 ? 0 : doc.coverages.undecoded(rows.first);
  }

  int _rangeEndingAfter(int at) {
    final u = doc.undecodedRanges;
    var lo = 0, hi = u.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      u.at(mid) + u.len(mid) <= at ? lo = mid + 1 : hi = mid;
    }
    return lo;
  }

  int undecodedAt(int at) {
    final i = _rangeEndingAfter(at);
    return i < doc.undecodedRanges.length && doc.undecodedRanges.at(i) <= at
        ? i
        : -1;
  }

  int nextUndecoded(int after) {
    final u = doc.undecodedRanges;
    var i = _rangeEndingAfter(after);
    if (i < u.length && u.at(i) <= after) i++;
    return i < u.length ? i : (u.length == 0 ? -1 : 0);
  }

  late final Map<int, int> _objectAt = {
    for (var o = 0; o < doc.objects.length; o++) doc.objects.record(o): o,
  };

  int objectOf(int record) {
    var c = record;
    while (c >= 0 && !_objectAt.containsKey(c)) {
      c--;
    }
    if (c < 0) return lwNone;
    var o = _objectAt[c]!;
    while (o != lwNone && doc.records.end(doc.objects.record(o)) <= record) {
      o = doc.objects.parent(o);
    }
    return o;
  }

  bool opensObject(int record) => _objectAt.containsKey(record);

  LwAttribute? attributeOf(int record) {
    final r = doc.records;
    final space = switch (r.shape(record)) {
      LwRecordShape.object => null,
      LwRecordShape.number => LwIdSpace.attribute,
      LwRecordShape.bytes =>
        r.flags(record).has(LwRecordFlags.opcode)
            ? LwIdSpace.opcode
            : LwIdSpace.attribute,
      LwRecordShape.reference => LwIdSpace.reference,
      LwRecordShape.list => LwIdSpace.list,
      LwRecordShape.token => LwIdSpace.token,
    };
    return space == null ? null : LwAttribute.of(space, r.id(record));
  }

  String sectionLabel(int section) {
    final s = doc.sections;
    final name = s.name(section);
    return '\'${doc.sectionTag(section)}\' ${s.id(section)}${name.isEmpty ? '' : ' "${doc.text(name)}"'}';
  }

  String objectLabel(int object) =>
      'oid ${doc.objects.oid(object)} ${doc.className(object)}';

  String rowLabel(int extent) {
    final row = doc.extents.row(extent);
    return switch (doc.extents.table(extent)!) {
      LwTable.file => 'file \'${doc.fileKind()}\'',
      LwTable.sections => 'section ${sectionLabel(row)}',
      LwTable.records when _objectAt[row] != null => objectLabel(
        _objectAt[row]!,
      ),
      LwTable.records => attributeOf(row)?.name ?? 'record #$row',
      final table => '${table.name} #$row',
    };
  }
}
