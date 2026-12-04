import 'package:labwright_rsrc/labwright_rsrc.dart';

const int _plainInset = 1;
const int _wideInset = 2;

final class DiagramTables {
  DiagramTables(this.document) {
    final objects = document.objects;
    for (var o = 0; o < objects.length; o++) {
      _rowOf[objects.oid(o)] = o;
    }
    final labels = document.labels;
    for (var l = 0; l < labels.length; l++) {
      _labelOf[labels.object(l)] = l;
    }
    final texts = document.objectTexts;
    for (var t = 0; t < texts.length; t++) {
      (_textsOf[texts.object(t)] ??= []).add(t);
    }
  }

  final RsrcDocument document;
  final Map<int, int> _rowOf = {};
  final Map<int, int> _labelOf = {};
  final Map<int, List<int>> _textsOf = {};

  int rowOf(int oid) => _rowOf[oid] ?? lwNone;

  int labelOf(int oid) => _labelOf[rowOf(oid)] ?? lwNone;

  LwLabelFlags labelFlags(int oid) {
    final l = labelOf(oid);
    return LwLabelFlags(l == lwNone ? 0 : document.labels.flags(l));
  }

  bool labelHas(int oid, LwLabelFlags flag) => labelFlags(oid).has(flag);

  int labelInset(int oid) =>
      labelHas(oid, LwLabelFlags.inset) ? _wideInset : _plainInset;

  int? labelCellHeight(int oid) {
    final l = labelOf(oid);
    if (l == lwNone) return null;
    final font = document.labels.font(l);
    return font == lwNone ? null : document.fonts.resolvedSize(font);
  }

  List<String> textsOf(int oid, LwObjectTextKind kind) => [
    for (final t in _textsOf[rowOf(oid)] ?? const <int>[])
      if (document.objectTexts.kind(t) == kind.value)
        document.text(document.objectTexts.text(t)),
  ];
}
