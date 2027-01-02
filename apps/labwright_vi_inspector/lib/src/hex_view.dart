import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'span_annotations.dart';

const int _bytesPerRow = 16;
const double _rowHeight = 18;
const int _printableFirst = 0x20;
const int _printableEnd = 0x7f;
const int _unprintable = 0x2e;

String hexRow(Uint8List bytes, int row) {
  final start = row * _bytesPerRow;
  final end = (start + _bytesPerRow).clamp(0, bytes.length);
  final out = StringBuffer(start.toRadixString(16).padLeft(8, '0'))
    ..write('  ');
  for (var i = start; i < start + _bytesPerRow; i++) {
    out.write(
      i < end ? '${bytes[i].toRadixString(16).padLeft(2, '0')} ' : '   ',
    );
  }
  out.write(' ');
  for (var i = start; i < end; i++) {
    final b = bytes[i];
    out.writeCharCode(
      b >= _printableFirst && b < _printableEnd ? b : _unprintable,
    );
  }
  return out.toString();
}

class HexView extends StatelessWidget {
  const HexView({super.key, required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Scrollbar(
    child: ListView.builder(
      primary: true,
      itemExtent: _rowHeight,
      itemCount: (bytes.length + _bytesPerRow - 1) ~/ _bytesPerRow,
      itemBuilder: (context, row) => Text(
        hexRow(bytes, row),
        maxLines: 1,
        softWrap: false,
        style: const TextStyle(fontFamily: monospace, fontSize: 12.5),
      ),
    ),
  );
}
