/// `VICD` - VI Compiled Code: [ViCompiledCode], a view of the header [ViCompiledCodeLayout]
/// declares and of the `CODE` chunk the row of `compiled_code` locates.
library;

import 'dart:typed_data';

import '../byte_record.dart';
import '../container.dart' show fourCcText;
import '../doc/vi_doc.dart';
import '../generated/block_views.dart';
import '../generated/catalogue.dart';
import '../generated/doc_tables.dart';
import '../viparse.dart' show ViFormatException;

final class ViCompiledCode extends ByteRecord {
  /// The view of [bytes] decoded as a loose `VICD` section.
  ViCompiledCode(Uint8List bytes) : this.ofSection(ViSection.loose(BlockTag.vicd.tag, bytes));

  /// The view of a parsed [section].
  ViCompiledCode.ofSection(ViSection section) : super.decoded(section.bytes) {
    final tables = section.doc.tables;
    final rows = tables.compiledCode;
    final row = rows.section.indexOf(section.row);
    if (row < 0) throw StateError('${section.tag} is not compiled code');
    final fault = CodeFault.of(rows.fault[row]);
    if (fault != CodeFault.none) throw ViFormatException('${section.tag}: ${fault.name} at ${rows.faultAt[row]}');
    chunk = CodeChunk.of(rows.chunk[row]);
    codeEnd = rows.chunkAt[row];
    final first = rows.symbolsFirst[row];
    _nameOffsets = Uint32List.sublistView(tables.codeSymbol.at, first, first + rows.symbolsCount[row]);
  }

  /// The form of the `CODE` chunk.
  late final CodeChunk chunk;

  /// Where the `CODE` chunk starts.
  late final int codeEnd;

  late final Uint32List _nameOffsets;

  /// The target architecture.
  CodeArchitecture get architecture => CodeArchitecture.of(fourCcText(ViCompiledCodeLayout.architecture.read(view)))!;

  /// An offset; role TODO.
  int get codeStart => ViCompiledCodeLayout.codeStart.read(view);

  /// A size; role TODO.
  int get codeSize => ViCompiledCodeLayout.codeSize.read(view);

  /// Bit 0x100 selects where the pointer to the chunk lies.
  int get layoutWord => ViCompiledCodeLayout.layoutWord.read(view);

  /// Bits TODO.
  int get flags => ViCompiledCodeLayout.flags.read(view);

  /// The fixups and the machine code, up to [codeEnd]; not decoded.
  Uint8List get fixupsAndCode => Uint8List.sublistView(view, ViCompiledCodeLayout.located.offset, codeEnd);

  int get symbolCount => _nameOffsets.length;

  Uint8List symbolNameAt(int index) {
    final start = _nameOffsets[index] + Uint32List.bytesPerElement;
    return Uint8List.sublistView(view, start, start + view.getUint32(_nameOffsets[index], Endian.little));
  }
}
