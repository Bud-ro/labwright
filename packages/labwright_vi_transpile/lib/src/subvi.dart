import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

class LvCallee {
  const LvCallee({required this.caller, required this.fileName, required this.link});

  final LvViUnit caller;

  final String fileName;

  final LwLink? link;
}

typedef LvViResolver = LvViUnit? Function(LvCallee callee);

typedef LvClassResolver = LwDocument? Function(List<String> qualifiedName);

extension LvLinkNames on LwLink {
  List<String> get qualifiedName => [...name, if (class$?.member case final m? when m.isNotEmpty) m];
}

class LvViUnit {
  LvViUnit({required this.fileName, required this.document, this.path, List<LwLink>? links})
    : _links = links,
      _owned = false;

  LvViUnit._parsed({required this.fileName, required this.document, this.path}) : _links = null, _owned = true;

  final bool _owned;

  final List<LwLink>? _links;

  final String fileName;

  final String? path;

  final LwDocument document;

  LwDoc get doc => document.doc;

  /// The VI of [document], which is a VI or a control with a block diagram.
  LwVi get vi => doc.vi!;

  static LvViUnit? parse(
    Uint8List bytes, {
    required String fileName,
    String? path,
    LwDocSource source = LwDocSource.rsrc,
  }) {
    final LwDocument document;
    try {
      document = LwDocument.parse(bytes, source: source);
    } on LwException {
      return null;
    }
    if (document.doc.vi?.blockDiagram.root != null) {
      return LvViUnit._parsed(fileName: fileName, document: document, path: path);
    }
    document.release();
    return null;
  }

  void release() {
    if (_owned) document.release();
  }

  late final List<LwLink> links =
      _links ??
      [
        for (final link in vi.blockDiagram.links)
          if (link.kind == LwLinkKind.iuvi) link,
      ];

  late final List<LwTypeFunctionParameter> _pane = vi.types.connectorPane?.function?.parameters ?? const [];

  int get paneWidth => _pane.length;

  late final Map<int, int?> _paneTerminals = () {
    final terminals = <int, int?>{};
    void visit(LwObject object) {
      if (object.dco case final dco? when object.typeDescIndex != null) {
        terminals[dco.conNum] = terminals.containsKey(dco.conNum) ? null : dco.terminal?.oid;
      }
      object.children.forEach(visit);
    }

    if (vi.frontPanel.root case final root?) visit(root);
    return terminals;
  }();

  int? paneTerminal(int pane) => pane < 0 || pane >= paneWidth ? null : _paneTerminals[pane];

  LwType? paneType(int pane) {
    if (pane < 0 || pane >= paneWidth) return null;
    final type = _pane[pane].type;
    return type.code == LwTypeCode.void$ ? null : type;
  }
}
