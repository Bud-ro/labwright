import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'lv_type.dart';

class LvPath {
  const LvPath(this.base, this.components, {required this.inViLib});

  final LwPathBase base;

  final List<String> components;

  final bool inViLib;

  String get text => components.join(r'\');
}

class LvLink {
  LvLink(this.doc, this.row);

  final RsrcDocument doc;

  final int row;

  late final List<String> qualifiedName = [
    for (var i = 0; i < doc.linkNames.textsCount(row); i++) doc.text(doc.texts.text(doc.linkNames.textsFirst(row) + i)),
  ];

  late final LvPath? path = () {
    final paths = doc.linkPaths;
    for (var p = 0; p < paths.length; p++) {
      if (paths.link(p) != row) continue;
      final base = paths.base(p);
      if (base == LwPathBase.other || base == LwPathBase.none) return null;
      final first = paths.partsFirst(p);
      return LvPath(base, [
        for (var i = first; i < first + paths.partsCount(p); i++) doc.text(doc.derivedTexts.text(i)),
      ], inViLib: paths.inViLib(p));
    }
    return null;
  }();
}

const LwTag _subViLinkTag = LwTag.libd;

final int _subViLinkKind = fourccOf('IUVI');

List<int> lvSubViLinkRows(RsrcDocument doc) {
  final sections = doc.sections;
  final tag = _subViLinkTag.value;
  final kind = _subViLinkKind;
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

/// A call node's callee as its caller states it: the file name the node draws and the caller's
/// link entry for it, which carries the callee's qualified name and path record.
class LvCallee {
  const LvCallee({required this.caller, required this.fileName, required this.link});

  final LvViUnit caller;

  final String fileName;

  final LvLink? link;
}

typedef LvViResolver = LvViUnit? Function(LvCallee callee);

/// The private data control of the class a qualified name denotes (`Lib.lvlib`, `X.lvclass`);
/// null when the class is not supplied.
typedef LvClassResolver = RsrcDocument? Function(List<String> qualifiedName);

class LvViUnit {
  LvViUnit({required this.fileName, required this.doc, this.path, List<LvLink>? links, int? paneWidth})
    : _links = links,
      _paneWidth = paneWidth;

  final List<LvLink>? _links;

  final int? _paneWidth;

  final String fileName;

  /// The VI's file on disk, from which its relative links resolve; null for a VI held in memory.
  final String? path;

  final RsrcDocument doc;

  static LvViUnit? parse(Uint8List bytes, {required String fileName, String? path}) {
    final RsrcDocument doc;
    try {
      doc = RsrcDocument.parse(bytes);
    } on RsrcException {
      return null;
    }
    final objects = doc.objects;
    for (var i = 0; i < objects.length; i++) {
      if (objects.heap(i) == LwHeapKind.diagram) return LvViUnit(fileName: fileName, doc: doc, path: path);
    }
    return null;
  }

  /// The block diagram's sub-VI link entries: each callee's qualified name and path record.
  late final List<LvLink> links = _links ?? [for (final row in lvSubViLinkRows(doc)) LvLink(doc, row)];

  late final int paneWidth = _paneWidth ?? paneSlotCount(doc);

  /// The oid of the block-diagram terminal of the control behind pane terminal [paneIndex].
  int? paneTerminal(int paneIndex) {
    if (paneIndex < 0 || paneIndex >= paneWidth) return null;
    final controls = doc.controls;
    for (var c = 0; c < controls.length; c++) {
      if (controls.paneIndex(c) != paneIndex) continue;
      final node = controls.diagramTerminal(c);
      return node == lwNone ? null : doc.objects.oid(doc.nodes.object(node));
    }
    return null;
  }

  LvType? paneType(int paneIndex) {
    if (paneIndex < 0 || paneIndex >= paneSlotCount(doc)) return null;
    final type = doc.typeMembers.type(doc.typeViews.membersFirst(doc.summaries.connector(0)) + paneIndex);
    return type == lwNone || doc.types.code(type) == LwTypeCode.voidType.value ? null : LvType.at(doc, type);
  }

  int? rowOf(int oid) => doc.objects.find(oid);
}

/// The number of slots on [doc]'s connector pane: the parameters of its connector when that is a function.
int paneSlotCount(RsrcDocument doc) {
  final connector = doc.summaries.connector(0);
  if (connector == lwNone || doc.types.shape(connector) != LwTypeShape.function) return 0;
  return doc.typeViews.membersCount(connector);
}
