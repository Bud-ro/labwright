import 'package:labwright_rsrc_parse/src/cells/cell_versions.dart';
import 'package:test/test.dart';

import '../corpus_dirs.dart';

const _laws = {'moved', 'relabelled', 'cloned', 'others', 'undone'};

String _row(CellPlace p) => '${p.object.oid}:${p.object.classCode}:${p.parentOid}:${p.object.bounds}:${p.object.label}';

CellPlace _at(CellHeap heap, List<int> chain) => chain.fold(heap.top, (p, k) => p.child(k));

Map<String, int> _census(CorpusVi vi) {
  final c = <String, int>{};
  void bad(String k) => c[k] = (c[k] ?? 0) + 1;
  if (isNonRsrcFixture(vi.path)) return c;
  final CellVersions versions;
  try {
    versions = CellVersions.parse(vi.bytes);
  } on Object {
    return c;
  }
  try {
    final diagrams = [
      for (final h in versions.heaps)
        if (h.tag == 'BDHb') h,
    ];
    if (diagrams.isEmpty) return c;
    var primary = diagrams.first;
    int placed(CellHeap h) => h.places.where((p) => p.object.bounds != null).length;
    for (final h in diagrams) {
      if (placed(h) > placed(primary)) primary = h;
    }
    final (tag, index) = (primary.tag, primary.index);
    CellHeap current() => versions.heap(tag, index);
    final places = primary.places;
    final movable = places.where((p) => p.object.bounds != null).firstOrNull;
    final labelled = places.where((p) => p.object.hasLabel).firstOrNull;
    final leaf = places.where((p) => p.object.bounds != null && p.object.children.isEmpty).firstOrNull;
    if (movable == null && labelled == null && leaf == null) return c;
    final first = versions.serialize(mode: CellEmitMode.inflated);
    final expected = [for (final p in places) _row(p)];
    if (movable != null) {
      versions.moveObject(_at(current(), movable.chain), dx: 3, dy: 5);
      final moved = _row(_at(current(), movable.chain));
      if (moved == expected[places.indexOf(movable)]) bad('moved');
      expected[places.indexOf(movable)] = moved;
    }
    if (labelled != null) {
      versions.setLabel(_at(current(), labelled.chain), '${labelled.object.label}+');
      final relabelled = _row(_at(current(), labelled.chain));
      if (relabelled == expected[places.indexOf(labelled)]) bad('relabelled');
      expected[places.indexOf(labelled)] = relabelled;
    }
    var keys = [for (final p in places) p == movable ? 'moved' : (p == labelled ? 'relabelled' : 'others')];
    final uid = versions.maxUid;
    if (leaf != null && uid != null) {
      final original = _at(current(), leaf.chain);
      final clone = versions.cloneObject(original);
      if (clone.object.oid != uid + 1 ||
          _row(clone).replaceFirst('${clone.object.oid}:', '${leaf.object.oid}:') != _row(original)) {
        bad('cloned');
      }
      final at = places.indexOf(leaf) + 1;
      expected.insert(at, _row(clone));
      keys = [...keys.sublist(0, at), 'cloned', ...keys.sublist(at)];
    }
    final again = CellVersions.parse(versions.serialize(mode: CellEmitMode.inflated));
    final reread = again.heap(tag, index).places;
    if (reread.length != expected.length) {
      bad('others');
    } else {
      for (var i = 0; i < expected.length; i++) {
        if (_row(reread[i]) != expected[i]) bad(keys[i]);
      }
    }
    again.dispose();
    while (versions.undo()) {}
    final undone = versions.serialize(mode: CellEmitMode.inflated);
    if (undone.length != first.length ||
        [for (var i = 0; i < first.length; i++) undone[i] == first[i]].contains(false)) {
      bad('undone');
    }
  } on CellEditRefused {
    bad('others');
  } finally {
    versions.dispose();
  }
  return c;
}

const cellEditLaw = CorpusLaw('cell_edit', _census);

void cellEditTests() {
  test(
    'a move, a relabel and a clone on cells survive a round trip, and the first version writes what it wrote',
    () async {
      expect(await cellEditLaw.nonzero(_laws), isEmpty);
    },
  );
}
