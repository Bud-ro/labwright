import 'dart:convert';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'library_gaps.dart';

class LvLink {
  LvLink(this.doc, this.row);

  final RsrcDocument doc;

  final int row;

  late final List<String> qualifiedName = [
    for (var i = 0; i < doc.links.nameCount(row); i++)
      doc.text(doc.texts.text(doc.links.nameFirst(row) + i), encoding: latin1),
  ];

  late final LvPath? path = lvLinkPath(doc, row);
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

  late final LvGaps gaps = LvGaps(doc);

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

  late final int paneWidth = _paneWidth ?? lvPaneWidth(doc);

  /// The oid of the block-diagram terminal of the control behind pane terminal [paneIndex].
  int? paneTerminal(int paneIndex) {
    if (paneIndex < 0 || paneIndex >= paneWidth) return null;
    final controls = doc.controls;
    for (var i = 0; i < controls.length; i++) {
      if (controls.paneTerminal(i) != paneIndex) continue;
      final node = controls.diagramTerminal(i);
      return node == lwNone ? null : doc.objects.oid(doc.nodes.object(node));
    }
    return null;
  }
}
