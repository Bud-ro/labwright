import 'dart:convert';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'lv_type.dart';

const int kLvTimestampFlavor = 6;

const int kLvClassInstanceRefnumKind = 30;

const int kLvClusterVariantSignalCode = 0x51;

const int kLvTypedRefnumSignalCode = 0x71;

const int kLvUntypedSignalCode = 0xff;

const int kLvRelativePathType = 1;

const String _subViLinkTag = 'LIbd';

const String _subViLinkKind = 'IUVI';

const String _paneTag = 'CONP';

const String _holderClass = 'Terminal holder';

const String _signalClass = 'Signal';

const String _caseSelectorLabelClass = 'Case selector label';

const String _textLabelClass = 'Label';

const List<String> kLvInPlacePairClasses = ['In Place Element part (0x0158)', 'In Place Element part (0x0159)'];

const int _pathHead = 4;

const int _halfWord = 2;

const int _byteBits = 8;

const int _byteMask = 0xff;

const int _packedBytes = 4;

String lvUnpackShortText(int packed) {
  final codes = <int>[];
  for (var i = _packedBytes - 1; i >= 0; i--) {
    final code = packed >> (i * _byteBits) & _byteMask;
    if (code != 0 || codes.isNotEmpty) codes.add(code);
  }
  return String.fromCharCodes(codes);
}

int? _classCode(String name) {
  final classes = LwCatalogue.classes;
  for (var i = 0; i < classes.length; i++) {
    if (classes.heap(i) == LwHeapKind.diagram.value && classes.name(i) == name) return classes.code(i);
  }
  return null;
}

final int? _holderCode = _classCode(_holderClass);

final int? _signalCode = _classCode(_signalClass);

final int? _caseSelectorLabelCode = _classCode(_caseSelectorLabelClass);

final int? _textLabelCode = _classCode(_textLabelClass);

final Set<int> _inPlacePairCodes = {
  for (final name in kLvInPlacePairClasses)
    if (_classCode(name) case final code?) code,
};

List<int> lvSubViLinkRows(RsrcDocument doc) {
  final sections = doc.sections;
  final tag = fourccOf(_subViLinkTag);
  final kind = fourccOf(_subViLinkKind);
  for (var s = 0; s < sections.length; s++) {
    if (sections.tag(s) != tag) continue;
    if (sections.bodyTable(s) != LwTable.linkLists) return const [];
    final list = sections.body(s);
    final first = doc.linkLists.linksFirst(list);
    return [
      for (var k = first; k < first + doc.linkLists.linksCount(list); k++)
        if (doc.links.kind(k) == kind) k,
    ];
  }
  return const [];
}

class LvPath {
  const LvPath(this.type, this.components);

  final int type;

  final List<String> components;

  String get text => components.join(r'\');
}

LvPath? lvLinkPath(RsrcDocument doc, int link) {
  final part = doc.links.path(link);
  return part == lwNone ? null : lvPathBody(doc.bytes(doc.linkParts.bytes(part)));
}

String? lvPathBodyText(Uint8List body) {
  final path = lvPathBody(body);
  return path == null || path.components.isEmpty ? null : path.text;
}

LvPath? lvPathBody(Uint8List bytes) {
  if (bytes.length < _pathHead) return null;
  final view = ByteData.sublistView(bytes);
  final type = view.getUint16(0);
  final count = view.getUint16(_halfWord);
  final components = <String>[];
  var at = _pathHead;
  for (var i = 0; i < count; i++) {
    if (at >= bytes.length) return null;
    final length = bytes[at];
    if (at + 1 + length > bytes.length) return null;
    components.add(latin1.decode(bytes.sublist(at + 1, at + 1 + length)));
    at += 1 + length;
  }
  return LvPath(type, components);
}

int lvPaneWidth(RsrcDocument doc) {
  final sections = doc.sections;
  final tag = fourccOf(_paneTag);
  for (var s = 0; s < sections.length; s++) {
    if (sections.tag(s) != tag || sections.bodyTable(s) != LwTable.typeRefs) continue;
    final ref = sections.body(s);
    final type = switch (doc.typeRefs[ref].form) {
      LwTypeRefForm.typeRefIndex => _topLevel(doc, doc.typeRefs.index(ref) - 1),
      LwTypeRefForm.typeRefPool => _poolTop(doc, doc.typeRefs.pool(ref)),
      _ => null,
    };
    return type?.parameters.length ?? 0;
  }
  return 0;
}

LvType? _poolTop(RsrcDocument doc, int pool) {
  if (pool == lwNone || doc.typePools.topCount(pool) == 0) return null;
  final index = doc.words.value(doc.typePools.topFirst(pool));
  return LvType.at(doc, doc.typePools.typesFirst(pool) + index);
}

LvType? _topLevel(RsrcDocument doc, int position) {
  final pools = doc.typePools;
  for (var p = 0; p < pools.length; p++) {
    if (pools[p].grammar != LwTypeGrammar.pool) continue;
    if (position < 0 || position >= pools.topCount(p)) return null;
    final index = doc.words.value(pools.topFirst(p) + position);
    return LvType.at(doc, pools.typesFirst(p) + index);
  }
  return null;
}

class LvGaps {
  LvGaps(this.doc);

  final RsrcDocument doc;

  late final Map<int, int> _rowOfOid = {
    for (var i = 0; i < doc.objects.length; i++)
      if (doc.objects.heap(i) == LwHeapKind.diagram.value) doc.objects.oid(i): i,
  };

  int? rowOf(int oid) => _rowOfOid[oid];

  int oidOf(int row) => doc.objects.oid(row);

  Iterable<int> children(int row) sync* {
    final objects = doc.objects;
    final end = objects.end(row);
    for (var child = row + 1; child < end; child = objects.end(child)) {
      yield child;
    }
  }

  int? firstChild(int row) {
    final child = row + 1;
    return child < doc.objects.end(row) ? child : null;
  }

  late final Map<int, List<int>> _refsOf = () {
    final refs = <int, List<int>>{};
    final references = doc.references;
    for (var i = 0; i < references.length; i++) {
      final target = references.target(i);
      if (target == lwNone) continue;
      refs.putIfAbsent(references.owner(i), () => []).add(target);
    }
    return refs;
  }();

  List<int> referenced(int row) => _refsOf[row] ?? const [];

  late final Map<int, int> _frameOfObject = {
    for (var f = 0; f < doc.frames.length; f++) doc.frames.object(f): f,
  };

  int? frameOf(int row) {
    for (var p = doc.objects.parent(row); p != lwNone; p = doc.objects.parent(p)) {
      if (_frameOfObject[p] case final frame?) return frame;
    }
    return null;
  }

  bool onDiagram(int row) {
    for (var p = doc.objects.parent(row); p != lwNone; p = doc.objects.parent(p)) {
      if (doc.objects[p].role != LwClassRole.frame) continue;
      return _frameOfObject.containsKey(p) || doc.objects.parent(doc.objects.parent(p)) == lwNone;
    }
    return true;
  }

  late final Map<int, int> _recordOfHolder = () {
    final records = <int, int>{};
    final references = doc.references;
    for (var i = 0; i < references.length; i++) {
      final owner = references.owner(i), target = references.target(i);
      if (owner == lwNone || target == lwNone) continue;
      final code = doc.objects.classCode(owner);
      if (code == _holderCode || code == _signalCode || doc.objects.classCode(target) != _holderCode) continue;
      if (doc.objects[owner].role != LwClassRole.terminal) continue;
      records.putIfAbsent(target, () => owner);
    }
    return records;
  }();

  int? recordOfHolder(int holder) => _recordOfHolder[holder];

  int portRoleFlags(int holder) => switch (firstChild(holder)) {
    final record? => doc.objects.flags(record),
    null => 0,
  };

  String? portMemberName(int holder) => switch (firstChild(holder)) {
    final record? => typeName(record),
    null => null,
  };

  String? typeName(int row) {
    final label = LvType.at(doc, doc.objects.type(row))?.label?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  String? displayedCase(int structure) {
    for (final child in children(structure)) {
      if (doc.objects.classCode(child) == _caseSelectorLabelCode) return label(child);
    }
    return null;
  }

  String? label(int row) {
    final span = doc.objects.label(row);
    final short = doc.objects.shortText(row);
    final text = (span.isEmpty && short != 0 ? lvUnpackShortText(short) : doc.text(span, encoding: latin1)).trim();
    return text.isEmpty ? null : text;
  }

  String? constantLabel(int constant) {
    for (final shell in children(constant)) {
      for (final part in children(shell)) {
        if (doc.objects.classCode(part) != _textLabelCode) continue;
        if (label(part) case final text?) return text;
      }
    }
    return null;
  }

  ({List<int> classes, bool modelled}) inPlacePairs(int structure) {
    final classes = <int>[];
    for (final child in children(structure)) {
      final code = doc.objects.classCode(child);
      if (code == _holderCode || _frameOfObject.containsKey(child) || code == _textLabelCode) continue;
      classes.add(code);
    }
    return (classes: classes, modelled: classes.isNotEmpty && classes.every(_inPlacePairCodes.contains));
  }

  bool isInPlaceClusterPair(int code) => _classCode(kLvInPlacePairClasses.last) == code;

  LvType? typeOf(int row, {bool array = false}) {
    final type = LvType.at(doc, doc.objects.type(row));
    return array ? type?.element : type;
  }

  int? frameOfWire(int wire) => frameOf(doc.wires.object(wire));

  static List<String> refnumClass(LvType type) {
    if (!type.isRefnum || type.refnumKind != kLvClassInstanceRefnumKind) return const [];
    final rest = type.doc.bytes(type.doc.types.rest(type.row));
    if (rest.isEmpty) return const [];
    final count = rest[0];
    final limit = 1 + count;
    if (limit > rest.length) return const [];
    final names = <String>[];
    var pos = 1;
    while (pos < limit) {
      final length = rest[pos];
      if (length == 0) {
        pos++;
        continue;
      }
      if (pos + 1 + length > limit) return [latin1.decode(rest.sublist(1, limit))];
      names.add(latin1.decode(rest.sublist(pos + 1, pos + 1 + length)));
      pos += 1 + length;
    }
    return names;
  }
}

const int kLvTypedefDepth = 8;

LvType? lvThroughTypedefs(LvType? type) {
  for (var depth = 0; type != null && depth < kLvTypedefDepth; depth++) {
    if (!type.isTypedef) return type;
    type = type.base;
  }
  return null;
}

LvType? lvClusterBase(LvType? type) {
  for (var depth = 0; type != null && depth < kLvTypedefDepth; depth++) {
    if (type.isCluster) return type;
    if (!type.isTypedef) return null;
    type = type.base;
  }
  return null;
}

String lvClusterShape(LvType type) {
  final members = (lvClusterBase(type) ?? type).members;
  return '${type.label ?? ''}|${members.map((member) => '${member.code}:${member.label ?? ''}').join(',')}';
}

extension LvEndpointGaps on LvGaps {
  List<int> endpoints(int wire) {
    final wires = doc.wires, ends = doc.wireEnds;
    final first = wires.endsFirst(wire);
    return [
      for (var e = first; e < first + wires.endsCount(wire); e++)
        if (ends.object(e) != lwNone) ends.object(e),
    ];
  }

  int? _refnumDimsOf(int row) {
    final own = lvThroughTypedefs(typeOf(row));
    if (own == null) return null;
    if (own.isRefnum) return 0;
    if (!own.isArray) return null;
    return lvThroughTypedefs(typeOf(row, array: true))?.isRefnum ?? false ? own.dimCount : null;
  }

  /// A refnum wire's dimensionality: from the descriptors of its endpoints' node-terminal parts
  /// when they agree, else zero when an endpoint's own descriptor is a scalar refnum.
  int? refnumWireDims(int wire, ({int typeCode, int? arrayDims}) signal, Set<int> refnumCodes) {
    if (!refnumCodes.contains(signal.typeCode) || signal.arrayDims != null) return null;
    int? answer;
    for (final endpoint in endpoints(wire)) {
      for (final part in children(endpoint)) {
        final dims = _refnumDimsOf(part);
        if (dims == null) continue;
        if (answer != null && answer != dims) return null;
        answer = dims;
      }
    }
    if (answer != null) return answer;
    for (final endpoint in endpoints(wire)) {
      if (_refnumDimsOf(endpoint) == 0) return 0;
    }
    return null;
  }

  /// The class a refnum wire carries, read from the class-instance descriptor of an endpoint or
  /// one of its node-terminal parts; null when none names one.
  List<String>? classOfEndpoint(int endpoint, {required bool array}) {
    for (final row in [endpoint, ...children(endpoint)]) {
      final own = lvThroughTypedefs(array ? typeOf(row, array: true) ?? typeOf(row) : typeOf(row));
      if (own == null) continue;
      final name = LvGaps.refnumClass(own);
      if (name.isNotEmpty) return name;
    }
    return null;
  }

  /// Whether an endpoint of a measure-data wire resolves a timestamp descriptor (the element's
  /// for an [array] wire), itself or through typedefs.
  bool endpointIsTimestamp(int endpoint, {required bool array}) {
    final type = lvThroughTypedefs(typeOf(endpoint, array: array));
    return type != null && type.code == LwTypeCodes.measureData && type.measureFlavor == kLvTimestampFlavor;
  }

  /// The one scalar descriptor the endpoints of an untyped wire resolve, through typedefs; null
  /// when none does or when two resolve different ones.
  LvType? scalarOfEndpoints(int wire) {
    LvType? reading;
    for (final endpoint in endpoints(wire)) {
      final own = lvThroughTypedefs(typeOf(endpoint));
      if (own == null || own.isArray) continue;
      if (reading != null && reading != own && !_sameDescriptor(reading, own)) return null;
      reading ??= own;
    }
    return reading;
  }

  static bool _sameDescriptor(LvType left, LvType right) {
    if (left.code != right.code || left.label != right.label) return false;
    return !left.isCluster || lvClusterShape(left) == lvClusterShape(right);
  }

  /// The cluster an endpoint of a cluster wire resolves: its own descriptor (the element's for
  /// an [array] wire), else its parent's; a scalar wire whose endpoint resolves a
  /// one-dimensional array of clusters carries that array's element.
  LvType? clusterOfEndpoint(int endpoint, {required bool array}) {
    int? row = endpoint;
    for (var depth = 0; row != null && depth < 2; depth++) {
      final type = typeOf(row, array: array);
      if (lvClusterBase(type) != null) return type;
      if (!array && depth == 0) {
        final own = typeOf(row);
        if (own != null && own.isArray && own.dimCount == 1) {
          final element = own.element;
          if (lvClusterBase(element) != null) return element;
        }
      }
      final parent = doc.objects.parent(row);
      row = parent == lwNone ? null : parent;
    }
    return null;
  }
}
