/// The pure-Dart writer of a document: [dataSegmentsOf] splits the data area into sections and
/// the gaps between them, and [emitDoc] re-emits the file around edited sections.
library;

import 'dart:typed_data';

import '../container.dart';
import '../generated/doc_tables.dart';
import '../viparse.dart' show ViFormatException;
import 'produce_doc.dart';

/// The data area of [t]'s file as its own sections in `secRel` order and the bytes between
/// them. A section that starts inside the one before it, or whose length word is not inside the
/// data area, is left to the gaps; one that runs past the data area ends the split.
List<ViDataSegment> dataSegmentsOf(DocTables t) {
  final container = t.container, sections = t.section;
  final data = Uint8List.sublistView(t.file, container.dataOffset[0], container.infoOffset[0]);
  final view = ByteData.sublistView(data);
  final secRels = <int>{for (var row = 0; row < container.ownSections[0]; row++) sections.secRel[row]}.toList()..sort();
  final segments = <ViDataSegment>[];
  var pos = 0;
  for (final secRel in secRels) {
    if (secRel < pos || secRel + 4 > data.length) continue;
    if (secRel > pos) segments.add(ViGap(Uint8List.sublistView(data, pos, secRel)));
    final end = secRel + 4 + view.getUint32(secRel);
    if (end > data.length) {
      segments.add(ViGap(Uint8List.sublistView(data, secRel)));
      pos = data.length;
      break;
    }
    segments.add(ViSectionData(secRel, Uint8List.sublistView(data, secRel + 4, end)));
    pos = end;
  }
  if (pos < data.length) segments.add(ViGap(Uint8List.sublistView(data, pos)));
  return segments;
}

/// The file of [t] with the sections at [payloadBySecRel]'s keys carrying those payloads, see
/// `ViDoc.emit`.
Uint8List emitDoc(DocTables t, Map<int, Uint8List> payloadBySecRel, {required bool realign}) {
  if (t.container.length == 0) throw StateError('the document was built without a file to write into');
  final layout = ViInfoLayout.parse(t.file);
  final dataOffset = t.container.dataOffset[0];
  final segments = <ViDataSegment>[];
  final unknown = payloadBySecRel.keys.toSet();
  var pos = 0, shifted = false;
  for (final segment in dataSegmentsOf(t)) {
    switch (segment) {
      case ViGap(:final bytes):
        if (shifted && realign) continue;
        segments.add(segment);
        pos += bytes.length;
      case ViSectionData(:final secRel, :final bytes):
        if (shifted && realign && pos & 3 != 0) {
          final pad = Uint8List(4 - (pos & 3));
          segments.add(ViGap(pad));
          pos += pad.length;
        }
        unknown.remove(secRel);
        final edited = payloadBySecRel[secRel] ?? bytes;
        if (edited.length != bytes.length) shifted = true;
        segments.add(ViSectionData(secRel, edited));
        pos += 4 + edited.length;
    }
  }
  if (unknown.isNotEmpty) throw ViFormatException('no section at secRel ${unknown.first} to edit');

  final info = layout.info;
  final out = Uint8List(dataOffset + pos + info.length);
  final view = ByteData.sublistView(out);
  out.setRange(0, dataOffset, t.file);
  view
    ..setUint32(RsrcLayout.infoOffset, dataOffset + pos)
    ..setUint32(RsrcLayout.dataSize, pos);
  final infoAt = dataOffset + pos;
  out.setRange(infoAt, out.length, info);

  final descriptorAt = <int, List<int>>{};
  for (var i = 0; i < layout.descriptorCount; i++) {
    final at = infoAt + layout.descriptorsAt + i * RsrcLayout.descriptorSize;
    (descriptorAt[view.getUint32(at + RsrcLayout.descriptorSecRel)] ??= []).add(at);
  }
  final finalSecRel = layout.finalEntrySecRel;
  var at = dataOffset;
  for (final segment in segments) {
    if (segment case ViSectionData(:final secRel)) {
      final moved = at - dataOffset;
      if (moved != secRel && !descriptorAt.containsKey(secRel) && secRel != finalSecRel) {
        throw ViFormatException('section at $secRel moved to $moved but no descriptor accounts for it');
      }
      for (final descriptor in descriptorAt[secRel] ?? const <int>[]) {
        if (view.getUint32(descriptor + RsrcLayout.descriptorSpace) == RsrcLayout.spaceWords[SectionSpace.own.index]) {
          view.setUint32(descriptor + RsrcLayout.descriptorSecRel, moved);
        }
      }
      if (secRel == finalSecRel) view.setUint32(infoAt + layout.nameTableAt + RsrcLayout.nameTableSecRel, moved);
      view.setUint32(at, segment.bytes.length);
      at += 4;
    }
    out.setRange(at, at + segment.bytes.length, segment.bytes);
    at += segment.bytes.length;
  }
  return out;
}
