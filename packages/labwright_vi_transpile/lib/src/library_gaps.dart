import 'dart:convert';
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

const String _caseSelectorLabelClass = 'Case selector label';

const String _textLabelClass = 'Label';

const int _pathHead = 4;

const int _halfWord = 2;

int? _classCode(String name) {
  final classes = LwCatalogue.classes;
  for (var i = 0; i < classes.length; i++) {
    if (classes.heap(i) == LwHeapKind.diagram.value && classes.name(i) == name) return classes.code(i);
  }
  return null;
}

final int? _caseSelectorLabelCode = _classCode(_caseSelectorLabelClass);

final int? _textLabelCode = _classCode(_textLabelClass);

class LvGaps {
  LvGaps(this.doc);

  final RsrcDocument doc;

  Iterable<int> _children(int row) sync* {
    final objects = doc.objects;
    final end = objects.end(row);
    for (var child = row + 1; child < end; child = objects.end(child)) {
      yield child;
    }
  }

  late final Map<int, int> _frameOfObject = {
    for (var f = 0; f < doc.frames.length; f++) doc.frames.object(f): f,
  };

  int? rootFrame() {
    final objects = doc.objects;
    for (var row = 0; row < objects.length; row++) {
      if (objects.heap(row) != LwHeapKind.diagram.value || objects.parent(row) != lwNone) continue;
      for (final child in _children(row)) {
        if (objects[child].role == LwClassRole.frame) return objects.oid(child);
      }
    }
    return null;
  }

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

  int selectorShortText(int structure) {
    for (final child in _children(structure)) {
      if (doc.objects.classCode(child) == _caseSelectorLabelCode) return doc.objects.shortText(child);
    }
    return 0;
  }

  int constantShortLabel(int constant) {
    for (final shell in _children(constant)) {
      for (final part in _children(shell)) {
        if (doc.objects.classCode(part) != _textLabelCode) continue;
        if (doc.objects.label(part).len != 0) continue;
        final short = doc.objects.shortText(part);
        if (short != 0) return short;
      }
    }
    return 0;
  }
}

String? lvPathBodyText(Uint8List bytes) {
  if (bytes.length < _pathHead) return null;
  final count = ByteData.sublistView(bytes).getUint16(_halfWord);
  final components = <String>[];
  var at = _pathHead;
  for (var i = 0; i < count; i++) {
    if (at >= bytes.length) return null;
    final length = bytes[at];
    if (at + 1 + length > bytes.length) return null;
    components.add(latin1.decode(bytes.sublist(at + 1, at + 1 + length)));
    at += 1 + length;
  }
  return components.isEmpty ? null : components.join(r'\');
}
