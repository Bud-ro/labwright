@DefaultAsset('package:labwright_rsrc_parse/labwright_cells')
library;

import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import '../block_tag.dart';
import '../container.dart' show fourCcWord;
import '../heap/heap.dart' show HeapRect;
import 'cell_doc.dart';

enum CellOp { set, splice, share }

enum CellEmitMode { stored, inflated }

enum _EditWord { root, cells, bytes }

enum _OutlineWord { heaps, counts, nodeSlots, nodeShape, wordSlots, wordShape, stepSlots, stepShape }

enum _HeapWord { tag, position, node, stepsAt, stepsLen }

enum NodeWord {
  oid,
  classCode,
  flags,
  top,
  left,
  bottom,
  right,
  labelAt,
  labelLen,
  refsAt,
  refsLen,
  kidsAt,
  kidsLen,
  boundsStepsAt,
  boundsStepsLen,
  labelStepsAt,
  labelStepsLen,
  openDepth,
}

enum _Link { target, stepsAt, stepsLen }

enum NodeFlag { bounds, label }

const int _anchored = 1 << 31;
const int _wordBits = 32;
const int _wordMask = 0xffffffff;
const int _halfBits = 16;
const int _halfMask = 0xffff;
const int _leadShift = 8;
const int _tagShift = 16;
const int _byteBits = 8;
const int _byteMask = 0xff;
const int _alternateBit = 1 << _byteBits;
const int _escapedLength = 0xff;
const int _carriageReturn = 0x0d;
const int _lineFeed = 0x0a;

@Native<Int32 Function(Pointer<Void>, Uint32, Pointer<Uint32>, Size, Pointer<Uint8>, Size, Pointer<Uint32>)>(
  symbol: 'lwc_edit',
  isLeaf: true,
)
external int _lwcEdit(
  Pointer<Void> doc,
  int root,
  Pointer<Uint32> program,
  int words,
  Pointer<Uint8> bytes,
  int len,
  Pointer<Uint32> out,
);

@Native<Int32 Function(Pointer<Void>, Uint32, Uint32, Pointer<Uint8>, Size, Pointer<Uint64>)>(
  symbol: 'lwc_emit',
  isLeaf: true,
)
external int _lwcEmit(Pointer<Void> doc, int root, int mode, Pointer<Uint8> out, int cap, Pointer<Uint64> len);

@Native<Int32 Function(Pointer<Void>, Uint32, Pointer<Uint64>)>(symbol: 'lwc_outline', isLeaf: true)
external int _lwcOutline(Pointer<Void> doc, int root, Pointer<Uint64> out);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint32>, Size, Pointer<Uint64>)>(symbol: 'lwc_compact', isLeaf: true)
external int _lwcCompact(Pointer<Void> doc, Pointer<Uint32> roots, int count, Pointer<Uint64> out);

final class CellEditRefused implements Exception {
  const CellEditRefused(this.status);

  final int status;

  @override
  String toString() => 'the cell editor refused the edit: ${CellStatus.values[status].name}';
}

void _check(int status) {
  if (status == CellStatus.ok.index) return;
  if (status == CellStatus.outOfMemory.index) throw const OutOfMemoryError();
  throw CellEditRefused(status);
}

final class CellProgram {
  CellProgram([this.base]);

  final int? base;
  final List<int> _words = [];
  final BytesBuilder _bytes = BytesBuilder(copy: false);
  int _byteLength = 0;

  void _path(List<int> steps, bool anchored) {
    _words
      ..add(steps.length | (anchored ? _anchored : 0))
      ..addAll(steps);
  }

  void _cell(CellKind kind, int lead, int tag, int a, int b) =>
      _words.addAll([kind.index | lead << _leadShift | tag << _tagShift, a, b]);

  void set(List<int> steps, CellKind kind, {int lead = 0, int tag = 0, int a = 0, int b = 0, bool anchored = false}) {
    _words.add(CellOp.set.index);
    _path(steps, anchored);
    _cell(kind, lead, tag, a, b);
  }

  void setBytes(List<int> steps, CellKind kind, List<int> bytes, {int lead = 0, int tag = 0}) {
    set(steps, kind, lead: lead, tag: tag, a: _byteLength, b: bytes.length);
    _bytes.add(bytes);
    _byteLength += bytes.length;
  }

  void splice(List<int> steps, int start, int remove) {
    _words.add(CellOp.splice.index);
    _path(steps, false);
    _words.addAll([start, remove, 0]);
  }

  void share(int from, List<int> fromSteps, List<int> steps, int at) {
    _words.addAll([CellOp.share.index, from]);
    _path(fromSteps, false);
    _path(steps, false);
    _words.add(at);
  }
}

typedef CellWords = ({int word0, int a, int b});

final class _Slots {
  Int64List addresses = Int64List(0);
  int shift = 0;

  void bind(Pointer<Uint64> slots, int count, int shift) {
    this.shift = shift;
    if (count == addresses.length) return;
    final grown = Int64List(count)..setRange(0, addresses.length, addresses);
    for (var k = addresses.length; k < count; k++) {
      grown[k] = slots[k];
    }
    addresses = grown;
  }

  @pragma('vm:prefer-inline')
  int address(int at, int width) => addresses[at >> shift] + (at & ((1 << shift) - 1)) * width;
}

final class CellObject {
  CellObject._(this._outline, this.node, Pointer<Uint32> p, this.children)
    : oid = p[NodeWord.oid.index],
      classCode = p[NodeWord.classCode.index],
      bounds = p[NodeWord.flags.index] & 1 << NodeFlag.bounds.index == 0
          ? null
          : HeapRect(
              top: p[NodeWord.top.index].toSigned(_wordBits),
              left: p[NodeWord.left.index].toSigned(_wordBits),
              bottom: p[NodeWord.bottom.index].toSigned(_wordBits),
              right: p[NodeWord.right.index].toSigned(_wordBits),
            ),
      hasLabel = p[NodeWord.flags.index] & 1 << NodeFlag.label.index != 0,
      _labelAt = p[NodeWord.labelAt.index],
      _labelLen = p[NodeWord.labelLen.index],
      _refsAt = p[NodeWord.refsAt.index],
      _refsLen = p[NodeWord.refsLen.index],
      _kidsAt = p[NodeWord.kidsAt.index],
      _boundsSteps = p[NodeWord.boundsStepsAt.index],
      _boundsStepsLen = p[NodeWord.boundsStepsLen.index],
      _labelSteps = p[NodeWord.labelStepsAt.index],
      _labelStepsLen = p[NodeWord.labelStepsLen.index],
      openDepth = p[NodeWord.openDepth.index];

  final CellOutline _outline;
  final int node;
  final int oid;
  final int classCode;
  final HeapRect? bounds;
  final bool hasLabel;
  final List<CellObject> children;
  final int openDepth;
  final int _labelAt, _labelLen, _refsAt, _refsLen, _kidsAt;
  final int _boundsSteps, _boundsStepsLen, _labelSteps, _labelStepsLen;

  String? get label {
    if (!hasLabel) return null;
    final bytes = _outline._versions._doc.byteSlots;
    final slot = byteSlotOf(bytes, _labelAt), at = byteOffsetOf(_labelAt);
    final codes = <int>[];
    for (var i = 0; i < _labelLen; i++) {
      final c = slot[at + i];
      if (c == _carriageReturn) {
        if (i + 1 < _labelLen && slot[at + i + 1] == _lineFeed) continue;
        codes.add(_lineFeed);
      } else {
        codes.add(c);
      }
    }
    return String.fromCharCodes(codes);
  }

  List<int> get refs => [for (var k = 0; k < _refsLen; k++) _outline._word(_refsAt + k * _Link.values.length)];

  List<int> _linkSteps(int base, int k) {
    final at = base + k * _Link.values.length;
    return _outline._steps(_outline._word(at + _Link.stepsAt.index), _outline._word(at + _Link.stepsLen.index));
  }

  List<int> childSteps(int k) => _linkSteps(_kidsAt, k);

  List<(int, List<int>)> get refSteps => [
    for (var k = 0; k < _refsLen; k++) (_outline._word(_refsAt + k * _Link.values.length), _linkSteps(_refsAt, k)),
  ];

  List<int> get boundsSteps => _outline._steps(_boundsSteps, _boundsStepsLen);

  List<int> get labelSteps => _outline._steps(_labelSteps, _labelStepsLen);
}

final class CellPlace {
  CellPlace._(this.heap, this.parent, this.index, this.object);

  final CellHeap heap;
  final CellPlace? parent;
  final int index;
  final CellObject object;

  late final List<int> steps = [...parent?.steps ?? heap.steps, ...?parent?.object.childSteps(index)];

  late final List<int> chain = [...?parent?.chain, if (parent != null) index];

  int? get parentOid => parent == null || parent!.parent == null ? null : parent!.object.oid;

  late final (int, int) _origin = switch (parent) {
    null => (0, 0),
    final p => switch (p.absBounds) {
      final b? => (b.top, b.left),
      null => p._origin,
    },
  };

  HeapRect? get absBounds {
    final b = object.bounds;
    if (b == null) return null;
    final (top, left) = _origin;
    return b.shift(top, left);
  }

  CellPlace child(int k) => CellPlace._(heap, this, k, object.children[k]);
}

final class CellHeap {
  CellHeap._(this.versions, this.version, this.tag, this.index, this.root, this.steps);

  final CellVersions versions;
  final int version;
  final String tag;
  final int index;
  final CellObject root;
  final List<int> steps;

  late final CellPlace top = CellPlace._(this, null, 0, root);

  late final List<CellPlace> places = () {
    final out = <CellPlace>[];
    void walk(CellPlace p) {
      for (var k = 0; k < p.object.children.length; k++) {
        final c = p.child(k);
        out.add(c);
        walk(c);
      }
    }

    walk(top);
    return out;
  }();

  late final Map<int, CellPlace> byId = {for (final p in places) p.object.oid: p};

  List<CellPlace> childrenOf(CellPlace place) => [
    for (var k = 0; k < place.object.children.length; k++) place.child(k),
  ];
}

final class CellOutline {
  CellOutline._(this._versions);

  final CellVersions _versions;
  final _Slots _nodes = _Slots(), _words = _Slots(), _stepBytes = _Slots();
  final List<CellObject?> _cache = [];
  final Uint64List _view = Uint64List(_OutlineWord.values.length);
  int built = 0;

  int _word(int at) => Pointer<Uint32>.fromAddress(_words.address(at, Uint32List.bytesPerElement)).value;

  List<int> _steps(int at, int len) {
    final p = Pointer<Uint8>.fromAddress(_stepBytes.address(at, 1));
    return [for (var i = 0; i < len; i++) p[i]];
  }

  void _bind() {
    void slots(_Slots s, _OutlineWord at, _OutlineWord shape) {
      final words = _view[shape.index];
      s.bind(Pointer<Uint64>.fromAddress(_view[at.index]), words & _wordMask, words >> _wordBits);
    }

    slots(_nodes, _OutlineWord.nodeSlots, _OutlineWord.nodeShape);
    slots(_words, _OutlineWord.wordSlots, _OutlineWord.wordShape);
    slots(_stepBytes, _OutlineWord.stepSlots, _OutlineWord.stepShape);
  }

  CellObject objectOf(int node) {
    if (node < _cache.length) {
      final hit = _cache[node];
      if (hit != null) return hit;
    } else {
      _cache.length = max(node + 1, _cache.length * 2);
    }
    final p = Pointer<Uint32>.fromAddress(_nodes.address(node, NodeWord.values.length * Uint32List.bytesPerElement));
    final kidsAt = p[NodeWord.kidsAt.index], kids = p[NodeWord.kidsLen.index];
    final children = List<CellObject>.generate(
      kids,
      (k) => objectOf(_word(kidsAt + k * _Link.values.length + _Link.target.index)),
      growable: false,
    );
    built++;
    return _cache[node] = CellObject._(this, node, p, children);
  }

  List<CellHeap> heapsOf(int root) {
    _check(_lwcOutline(_versions._doc.pointer, root, _view.address));
    _bind();
    final count = _view[_OutlineWord.counts.index] & _wordMask;
    final entries = Pointer<Uint32>.fromAddress(_view[_OutlineWord.heaps.index]);
    return [
      for (var h = 0; h < count; h++)
        CellHeap._(
          _versions,
          root,
          _tagText(entries[h * _HeapWord.values.length + _HeapWord.tag.index]),
          entries[h * _HeapWord.values.length + _HeapWord.position.index],
          objectOf(entries[h * _HeapWord.values.length + _HeapWord.node.index]),
          _steps(
            entries[h * _HeapWord.values.length + _HeapWord.stepsAt.index],
            entries[h * _HeapWord.values.length + _HeapWord.stepsLen.index],
          ),
        ),
    ];
  }
}

String _tagText(int word) => String.fromCharCodes([
  for (var shift = _wordBits - _byteBits; shift >= 0; shift -= _byteBits) word >> shift & _byteMask,
]);

final class CellVersions {
  CellVersions._(this._doc, int root) : _roots = [root] {
    outline = CellOutline._(this);
    _doc.bind();
  }

  factory CellVersions.parse(Uint8List file) {
    final doc = CellDoc.parse(file);
    return CellVersions._(doc, doc.root);
  }

  final CellDoc _doc;
  late final CellOutline outline;
  final List<int> _roots;
  int _at = parsed;
  final Uint32List _result = Uint32List(_EditWord.values.length);
  final Map<int, List<CellHeap>> _heaps = {};

  int get root => _roots[_at];

  static const int parsed = 0;

  int get position => _at;

  void group(int from) {
    if (_at <= from + 1) return;
    _roots.removeRange(from + 1, _at);
    _at = from + 1;
  }

  List<int> get history => List.unmodifiable(_roots);

  int get cellsWritten => _result[_EditWord.cells.index];

  int get bytesWritten => _result[_EditWord.bytes.index];

  void dispose() => _doc.dispose();

  List<CellHeap> heapsAt(int root) => _heaps[root] ??= outline.heapsOf(root);

  List<CellHeap> get heaps => heapsAt(root);

  CellHeap heap(String tag, [int index = 0]) => heaps.firstWhere((h) => h.tag == tag && h.index == index);

  CellWords cellAt(int root, List<int> steps) {
    var at = root;
    var slot = _doc.cellSlots[at >> cellShift];
    var w = (at & cellMask) * cellWords;
    for (final step in steps) {
      at = slot[w + 1] + step;
      slot = _doc.cellSlots[at >> cellShift];
      w = (at & cellMask) * cellWords;
    }
    return (word0: slot[w], a: slot[w + 1], b: slot[w + 2]);
  }

  int edit(CellProgram program) {
    if (program.base case final base? when base != root) {
      throw StateError('the edit was taken from version $base, which is not the current version $root');
    }
    final words = Uint32List.fromList(program._words);
    final bytes = program._bytes.toBytes();
    final carrier = bytes.isEmpty ? Uint8List(1) : bytes;
    _check(_lwcEdit(_doc.pointer, root, words.address, words.length, carrier.address, bytes.length, _result.address));
    _doc.bind();
    _roots
      ..length = _at + 1
      ..add(_result[_EditWord.root.index]);
    _at++;
    return root;
  }

  bool undo() {
    if (_at == 0) return false;
    _at--;
    return true;
  }

  bool redo() {
    if (_at + 1 == _roots.length) return false;
    _at++;
    return true;
  }

  Uint8List serialize({CellEmitMode mode = CellEmitMode.stored, int? version}) {
    final at = version ?? root;
    final len = Uint64List(1);
    _check(_lwcEmit(_doc.pointer, at, mode.index, nullptr.cast(), 0, len.address));
    final out = Uint8List(len[0]);
    _check(_lwcEmit(_doc.pointer, at, mode.index, out.address, out.length, len.address));
    return Uint8List.sublistView(out, 0, len[0]);
  }

  CellVersions compact() {
    final roots = Uint32List.fromList([root]);
    final out = Uint64List(1);
    _check(_lwcCompact(_doc.pointer, roots.address, roots.length, out.address));
    return CellVersions._(CellDoc.adopt(Pointer<Void>.fromAddress(out[0])), roots[0]);
  }

  List<int>? get _maxUidSteps {
    final blocks = cellAt(root, [ImageChild.blocks.index]);
    final muid = fourCcWord(BlockTag.muid.tag);
    for (var i = 0; i < blocks.b; i++) {
      final block = cellAt(root, [ImageChild.blocks.index, i]);
      if (cellKindOf(block.word0) != CellKind.block.index) continue;
      if (cellAt(root, [ImageChild.blocks.index, i, BlockChild.tag.index]).a != muid) continue;
      final steps = [ImageChild.blocks.index, i, BlockChild.sections.index, 0, SectionChild.body.index];
      final body = cellAt(root, steps);
      if (cellKindOf(body.word0) != CellKind.record.index || body.b == 0) return null;
      final value = cellAt(root, [...steps, 0]);
      if (cellKindOf(value.word0) != CellKind.integer.index) return null;
      return [...steps, 0];
    }
    return null;
  }

  int? get maxUid => switch (_maxUidSteps) {
    final steps? => cellAt(root, steps).a,
    null => null,
  };

  int allocateUid() {
    final steps = _maxUidSteps ?? (throw StateError('the file has no MUID section to allocate from'));
    final uid = cellAt(root, steps).a + 1;
    edit(CellProgram(root)..set(steps, CellKind.integer, lead: CellWord.be32.index, a: uid));
    return uid;
  }

  CellProgram moveProgram(CellPlace place, {required int dx, required int dy}) {
    if (place.object.bounds == null) throw ArgumentError('object ${place.object.oid} has no bounds record');
    final version = place.heap.version;
    final steps = [...place.steps, ...place.object.boundsSteps];
    final old = cellAt(version, steps);
    if (cellKindOf(old.word0) != CellKind.rect.index) {
      throw ArgumentError(
        'object ${place.object.oid} keeps its bounds in a ${CellKind.values[cellKindOf(old.word0)].name} cell',
      );
    }
    return CellProgram(version)..set(
      steps,
      CellKind.rect,
      lead: cellLeadOf(old.word0),
      tag: cellTagOf(old.word0),
      a: _shifted(old.a, dy, dx),
      b: _shifted(old.b, dy, dx),
    );
  }

  void moveObject(CellPlace place, {required int dx, required int dy}) => edit(moveProgram(place, dx: dx, dy: dy));

  CellProgram labelProgram(CellPlace place, String text) {
    if (!place.object.hasLabel) throw ArgumentError('object ${place.object.oid} has no label record');
    final version = place.heap.version;
    final steps = [...place.steps, ...place.object.labelSteps];
    final old = cellAt(version, steps);
    final codes = text.codeUnits;
    var tag = cellTagOf(old.word0);
    if (codes.length >= _escapedLength) tag &= ~_alternateBit;
    return CellProgram(version)..setBytes(steps, CellKind.string, codes, lead: cellLeadOf(old.word0), tag: tag);
  }

  void setLabel(CellPlace place, String text) => edit(labelProgram(place, text));

  CellProgram deleteProgram(CellPlace place) {
    final steps = place.steps;
    return CellProgram(place.heap.version)..splice(steps.sublist(0, steps.length - 1), steps.last, 1);
  }

  void deleteObject(CellPlace place) => edit(deleteProgram(place));

  CellPlace cloneObject(CellPlace place) {
    edit(cloneProgram(place));
    final heap = heaps.firstWhere((h) => h.tag == place.heap.tag && h.index == place.heap.index);
    return place.parent!.chain.fold(heap.top, (p, k) => p.child(k)).child(place.index + 1);
  }

  CellProgram cloneProgram(CellPlace place) {
    final uidSteps = _maxUidSteps ?? (throw StateError('the file has no MUID section to allocate from'));
    final version = place.heap.version;
    var next = cellAt(version, uidSteps).a;
    final source = place.steps;
    final program = CellProgram(version)..share(version, source, source.sublist(0, source.length - 1), source.last + 1);
    final ids = <int, int>{};
    void opens(CellObject o, List<int> rel) {
      final open = [...rel, for (var d = 0; d < o.openDepth; d++) 0];
      final old = cellAt(version, [...source, ...open]);
      if (cellKindOf(old.word0) != CellKind.open.index || old.b != o.oid) {
        throw StateError('object ${o.oid} does not open where its outline says');
      }
      ids[o.oid] = ++next;
      program.set(
        open,
        CellKind.open,
        lead: cellLeadOf(old.word0),
        tag: cellTagOf(old.word0) & _byteMask,
        a: old.a,
        b: next,
        anchored: true,
      );
      for (var k = 0; k < o.children.length; k++) {
        opens(o.children[k], [...rel, ...o.childSteps(k)]);
      }
    }

    void refs(CellObject o, List<int> rel) {
      for (final (target, steps) in o.refSteps) {
        final fresh = ids[target];
        if (fresh == null) continue;
        final at = [...rel, ...steps];
        final old = cellAt(version, [...source, ...at]);
        program.set(
          at,
          CellKind.ref,
          lead: cellLeadOf(old.word0),
          tag: cellTagOf(old.word0) & _byteMask,
          a: fresh,
          anchored: true,
        );
      }
      for (var k = 0; k < o.children.length; k++) {
        refs(o.children[k], [...rel, ...o.childSteps(k)]);
      }
    }

    opens(place.object, const []);
    refs(place.object, const []);
    program.set(uidSteps, CellKind.integer, lead: CellWord.be32.index, a: next);
    return program;
  }
}

int _shifted(int word, int dHigh, int dLow) =>
    ((word >> _halfBits) + dHigh & _halfMask) << _halfBits | (word + dLow & _halfMask);
