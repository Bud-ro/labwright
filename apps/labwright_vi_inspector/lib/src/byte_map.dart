import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'rsrc_facts.dart';

const int _lengthWord = 4;

final Expando<DocumentMap> _maps = Expando();

/// What the viewer can say of one byte of a section body.
enum ByteClass {
  /// In a field extent, in the value of a number record, or in a row of a table this document places
  /// only whole.
  decoded('decoded'),

  /// In a row of a table this document places field by field, but in none of the row's fields: its
  /// lengths, heads, padding, and values the reader does not place as fields.
  outsideFields('outside fields'),

  /// In a row of the undecoded ranges.
  undecoded('undecoded'),

  /// In the section's own extent and in no row of it: the body of a section that holds a file.
  nestedFile('nested file');

  const ByteClass(this.label);
  final String label;
}

final class DocumentMap {
  DocumentMap._(this.doc, this.starts, this.ends, this.parents, this._fielded)
    : image = doc.inflatedImage();

  factory DocumentMap.of(LwDocument doc) => _maps[doc] ??= _build(doc);

  final LwDocument doc;
  final Uint8List image;
  final Int32List starts;
  final Int32List ends;
  final Int32List parents;
  final List<bool> _fielded;

  static DocumentMap _build(LwDocument doc) {
    final extents = doc.extents;
    final n = extents.length;
    final starts = Int32List(n), ends = Int32List(n), parents = Int32List(n);
    final fielded = List.filled(LwTable.values.length, false);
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
      if (extents.fieldIndex(e) != lwNoField) {
        fielded[extents.table(e)!.index] = true;
      }
    }
    return DocumentMap._(doc, starts, ends, parents, fielded);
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

  ByteClass classAt(int at, int e) {
    final x = doc.extents;
    if (undecodedAt(at) >= 0) return ByteClass.undecoded;
    if (e < 0 || x.table(e) == LwTable.sections) return ByteClass.nestedFile;
    final table = x.table(e)!, row = x.row(e);
    return x.fieldIndex(e) != lwNoField ||
            !_fielded[table.index] ||
            table == LwTable.records &&
                doc.records.shape(row) == LwRecordShape.number &&
                at >= ends[e] - doc.records.extent(row)
        ? ByteClass.decoded
        : ByteClass.outsideFields;
  }

  ({int start, int end}) span(int extent) {
    final x = doc.extents;
    var end = ends[extent];
    if (x.table(extent) == LwTable.records &&
        x.fieldIndex(extent) == lwNoField) {
      final last = doc.extentOf(
        LwTable.records,
        doc.records.end(x.row(extent)) - 1,
      );
      if (last != lwNone && ends[last] > end) end = ends[last];
    }
    return (start: starts[extent], end: end);
  }

  List<int> chain(int extent) => [
    for (var e = extent; e >= 0; e = parents[e])
      if (doc.extents.fieldIndex(e) == lwNoField &&
          doc.extents.table(e) != LwTable.sections &&
          doc.extents.table(e) != LwTable.file)
        e,
  ];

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

  int _lastObjectFrom(int record) {
    final objects = doc.objects;
    for (var root = 0; root < objects.length; root = objects.end(root)) {
      final opening = objects.record(root);
      if (opening > record || doc.records.end(opening) <= record) continue;
      var lo = root, hi = objects.end(root);
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        objects.record(mid) <= record ? lo = mid + 1 : hi = mid;
      }
      return lo - 1;
    }
    return -1;
  }

  int objectAt(int extent) {
    final x = doc.extents;
    final r = chain(extent).where((e) => x.table(e) == LwTable.records);
    if (r.isEmpty) return lwNone;
    final record = x.row(r.first);
    var o = _lastObjectFrom(record);
    while (o >= 0 &&
        o != lwNone &&
        doc.records.end(doc.objects.record(o)) <= record) {
      o = doc.objects.parent(o);
    }
    return o < 0 ? lwNone : o;
  }

  int objectOpenedBy(int record) {
    final o = _lastObjectFrom(record);
    return o >= 0 && doc.objects.record(o) == record ? o : lwNone;
  }

  List<int> roots(int section) {
    if (doc.sections.bodyTable(section) != LwTable.heaps) return const [];
    final heap = doc.sections.body(section);
    final first = doc.heaps.recordsFirst(heap);
    final end = first + doc.heaps.recordsCount(heap);
    final objects = doc.objects;
    return [
      for (var o = 0; o < objects.length; o = objects.end(o))
        if (objects.record(o) >= first && objects.record(o) < end) o,
    ];
  }

  List<int> children(int object) => [
    for (
      var c = object + 1;
      c < doc.objects.end(object);
      c = doc.objects.end(c)
    )
      c,
  ];

  LwAttribute? attributeOf(int record) {
    final r = doc.records;
    final space = switch (r.shape(record)) {
      LwRecordShape.object => null,
      LwRecordShape.number => LwAttributeIdSpace.attribute,
      LwRecordShape.bytes =>
        r.flags(record).has(LwRecordFlags.opcode)
            ? LwAttributeIdSpace.opcode
            : LwAttributeIdSpace.attribute,
      LwRecordShape.reference => LwAttributeIdSpace.reference,
      LwRecordShape.list => LwAttributeIdSpace.list,
      LwRecordShape.token => LwAttributeIdSpace.token,
    };
    return space == null ? null : LwAttribute.of(space, r.id(record));
  }

  String sectionLabel(int section) {
    final s = doc.sections;
    final name = s.name(section);
    return '\'${doc.sectionTag(section)}\' ${s.id(section)}${name.isEmpty ? '' : ' "${doc.text(name)}"'}';
  }

  String objectLabel(int object) =>
      'oid ${doc.objects.oid(object)}  ${doc.className(object)}';

  String rowLabel(int extent) {
    final row = doc.extents.row(extent);
    return switch (doc.extents.table(extent)!) {
      LwTable.records => switch (objectOpenedBy(row)) {
        lwNone => attributeOf(row)?.name ?? 'record #$row',
        final o => objectLabel(o),
      },
      final table => '${table.name} #$row',
    };
  }
}
