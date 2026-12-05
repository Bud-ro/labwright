import 'dart:convert';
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
    for (var i = 0; i < doc.linkNames.textsCount(row); i++)
      doc.text(doc.texts.text(doc.linkNames.textsFirst(row) + i), encoding: latin1),
  ];

  late final LvPath? path = () {
    final paths = doc.linkPaths;
    for (var p = 0; p < paths.length; p++) {
      if (paths.link(p) != row) continue;
      final base = paths[p].base;
      if (base == LwPathBase.other) return null;
      final first = paths.partsFirst(p);
      return LvPath(base, [
        for (var i = first; i < first + paths.partsCount(p); i++) doc.text(doc.derivedTexts.text(i), encoding: latin1),
      ], inViLib: paths.inViLib(p) != 0);
    }
    return null;
  }();
}

const String _subViLinkTag = 'LIbd';

const String _subViLinkKind = 'IUVI';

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
      if (objects.heap(i) == LwHeapKind.diagram.value) return LvViUnit(fileName: fileName, doc: doc, path: path);
    }
    return null;
  }

  /// The block diagram's sub-VI link entries: each callee's qualified name and path record.
  late final List<LvLink> links = _links ?? [for (final row in lvSubViLinkRows(doc)) LvLink(doc, row)];

  /// The link entry naming [calleeFileName], or null when none or several do.
  LvLink? linkTo(String calleeFileName) {
    final lower = calleeFileName.toLowerCase();
    LvLink? found;
    for (final link in links) {
      if (link.qualifiedName.isEmpty || link.qualifiedName.last.toLowerCase() != lower) continue;
      if (found != null) return null;
      found = link;
    }
    return found;
  }

  late final int paneWidth = _paneWidth ?? doc.paneSlots.length;

  /// The oid of the block-diagram terminal of the control behind pane terminal [paneIndex].
  int? paneTerminal(int paneIndex) {
    if (paneIndex < 0 || paneIndex >= paneWidth || paneIndex >= doc.paneSlots.length) return null;
    final control = doc.paneSlots.control(paneIndex);
    if (control == lwNone) return null;
    final node = doc.controls.diagramTerminal(control);
    return node == lwNone ? null : doc.objects.oid(doc.nodes.object(node));
  }

  LvType? paneType(int paneIndex) =>
      paneIndex < 0 || paneIndex >= doc.paneSlots.length ? null : LvType.at(doc, doc.paneSlots.type(paneIndex));

  int? rowOf(int oid) => doc.find(LwTable.objects, oid);
}
