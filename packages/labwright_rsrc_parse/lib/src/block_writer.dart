import 'dart:typed_data';

import 'block_tag.dart';
import 'blocks/VICD_compiled_code.dart';
import 'blocks/vers_version.dart';
import 'container.dart';
import 'doc/native_doc.dart';
import 'doc/vi_doc.dart';
import 'generated/doc_tables.dart';
import 'viparse.dart' show ViFormatException;

/// Whether [serializeBlockPayload] has a model for the tag.
bool hasBlockWriter(String tag) => BlockTag.of(tag)?.hasWriter ?? false;

/// The inflated payload re-emitted through the tag's model, or null when the tag has no writer
/// or the re-emitted bytes differ. A tag with a declared layout is held to it without building
/// a document, by [version] where the layout reads by one.
Uint8List? serializeBlockPayload(String tag, Uint8List payload, {ViVersionWord? version}) {
  final blockTag = BlockTag.of(tag);
  if (blockTag == null || !blockTag.hasWriter) return null;
  final checked = checkBlockNative(fourCcWord(tag), payload, version: version?.word);
  if (checked.layout != BlockLayout.none) {
    if (checked.fault != BlockFault.none) {
      throw ViFormatException('$tag: ${checked.fault.name} at ${checked.faultAt}');
    }
    if (blockTag == BlockTag.vicd) ViCompiledCode(payload);
    return payload;
  }
  final out = blockTag.decodeRecord(payload)!.serialize();
  if (out.length != payload.length) return null;
  for (var i = 0; i < out.length; i++) {
    if (out[i] != payload[i]) return null;
  }
  return out;
}

Uint8List? serializeSection(ViSection section) {
  final blockTag = BlockTag.of(section.tag);
  if (blockTag == null || !blockTag.hasWriter) return null;
  final rows = section.doc.tables.blockDecode;
  if (section.row >= rows.length || rows.layout[section.row] == BlockLayout.none.index) {
    return serializeBlockPayload(section.tag, section.bytes);
  }
  final fault = BlockFault.of(rows.fault[section.row]);
  if (fault != BlockFault.none) {
    throw ViFormatException('${section.tag}: ${fault.name} at ${rows.faultAt[section.row]}');
  }
  if (blockTag == BlockTag.vicd) ViCompiledCode.ofSection(section);
  return section.bytes;
}
