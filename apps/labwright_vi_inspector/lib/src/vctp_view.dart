import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_facts.dart';
import 'span_annotations.dart';

typedef _TypeSpan = ({int row, int offset, int length});

class VctpCorrelationView extends StatefulWidget {
  VctpCorrelationView({super.key, required this.document});

  final RsrcDocument document;

  @override
  State<VctpCorrelationView> createState() => _VctpCorrelationViewState();
}

class _VctpCorrelationViewState extends State<VctpCorrelationView> {
  final _hexScroll = ScrollController();
  final _listScroll = ScrollController();
  late List<_TypeSpan> _types;

  late Uint8List _body;

  late List<int> _byteToSpan;

  int _selected = -1;

  int _selectedByte = -1;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(VctpCorrelationView old) {
    super.didUpdateWidget(old);
    if (!identical(old.document, widget.document)) {
      _selected = -1;
      _selectedByte = -1;
      _build();
    }
  }

  void _build() {
    final doc = widget.document;
    final pool = doc.extentOf(LwTable.typePools, 0);
    if (pool == lwNone) {
      _body = Uint8List(0);
      _types = const [];
    } else {
      final start = doc.extents.at(pool);
      _body = Uint8List.sublistView(
        doc.inflatedImage(),
        start,
        start + doc.extents.len(pool),
      );
      final first = doc.typePools.typesFirst(0);
      final end =
          first + doc.typePools.typesCount(0) + doc.typePools.nestedCount(0);
      _types = [
        for (var row = first; row < end; row++)
          if (doc.extentOf(LwTable.types, row) case final e when e != lwNone)
            (
              row: row,
              offset: doc.extents.at(e) - start,
              length: doc.extents.len(e),
            ),
      ];
    }
    _byteToSpan = List<int>.filled(_body.length, -1);
    for (var i = 0; i < _types.length; i++) {
      final type = _types[i];
      for (
        var b = type.offset;
        b < type.offset + type.length && b < _byteToSpan.length;
        b++
      ) {
        _byteToSpan[b] = i;
      }
    }
  }

  @override
  void dispose() {
    _hexScroll.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _select(int i, {bool fromHex = false, int byteOffset = -1}) {
    setState(() {
      _selected = i;
      _selectedByte = byteOffset;
    });
    if (i < 0 || i >= _types.length) return;
    if (_hexScroll.hasClients) {
      final row = _types[i].offset ~/ 16;
      _hexScroll.animateTo(
        (row * _kRowHeight).clamp(0.0, _hexScroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
    if (fromHex && _listScroll.hasClients) {
      _listScroll.animateTo(
        (i * _kTypeRowHeight - 80).clamp(
          0.0,
          _listScroll.position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_types.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'VCTP body did not frame into type descriptors.',
            style: TextStyle(color: Colors.grey),
          ),
        ),
      );
    }
    final rows = (_body.length + 15) ~/ 16;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Text(
            'Raw VCTP bytes (left) ↔ decoded type descriptors (right). Select a '
            'type to highlight its bytes; tap a byte to highlight its descriptor.',
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: Container(
                  color: const Color(0xFF1E1E1E),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: _rowWidth,
                      child: Scrollbar(
                        controller: _hexScroll,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: _hexScroll,
                          itemCount: rows,
                          itemExtent: _kRowHeight,
                          itemBuilder: (context, row) => _hexRow(row),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Scrollbar(
                        controller: _listScroll,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: _listScroll,
                          itemCount: _types.length,
                          itemExtent: _kTypeRowHeight,
                          itemBuilder: (context, i) => _typeRow(i),
                        ),
                      ),
                    ),
                    if (_selected >= 0) _detail(_types[_selected]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static const _offW = 66.0;
  static const _cellW = 21.0;
  static const _asciiW = 9.0;
  static const _gap = 14.0;
  static const _rowWidth = _offW + 16 * _cellW + _gap + 16 * _asciiW;

  Widget _hexRow(int row) {
    final body = _body;
    final base = row * 16;
    const hexStart = _offW;
    const asciiStart = _offW + 16 * _cellW + _gap;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) {
        final dx = d.localPosition.dx;
        int? off;
        if (dx >= hexStart && dx < hexStart + 16 * _cellW) {
          off = base + ((dx - hexStart) ~/ _cellW);
        } else if (dx >= asciiStart && dx < asciiStart + 16 * _asciiW) {
          off = base + ((dx - asciiStart) ~/ _asciiW);
        }
        if (off != null && off >= 0 && off < body.length) {
          final si = _byteToSpan[off];
          if (si >= 0) {
            _select(si, fromHex: true, byteOffset: off);
          } else {
            setState(() {
              _selected = -1;
              _selectedByte = off!;
            });
          }
        }
      },
      child: Row(
        children: [
          SizedBox(
            width: _offW,
            child: Text(
              '  ${base.toRadixString(16).padLeft(6, '0')}',
              style: const TextStyle(
                color: Color(0xFF888888),
                fontFamily: 'monospace',
                fontSize: 12.5,
              ),
            ),
          ),
          for (var i = 0; i < 16; i++) _cell(base + i, hex: true),
          const SizedBox(width: _gap),
          for (var i = 0; i < 16; i++) _cell(base + i, hex: false),
        ],
      ),
    );
  }

  Widget _cell(int offset, {required bool hex}) {
    final body = _body;
    if (offset >= body.length) return SizedBox(width: hex ? _cellW : _asciiW);
    final si = _byteToSpan[offset];
    final inSelected = si >= 0 && si == _selected;
    final byte = body[offset];
    final color = si < 0
        ? const Color(0xFF6E6E6E)
        : (inSelected ? Colors.white : const Color(0xFFBFA6E8));
    final text = hex
        ? byte.toRadixString(16).padLeft(2, '0')
        : (byte >= 0x20 && byte < 0x7f ? String.fromCharCode(byte) : '·');
    return Container(
      width: hex ? _cellW : _asciiW,
      alignment: Alignment.center,
      color: inSelected
          ? spanColorObject.withValues(alpha: 0.35)
          : (offset == _selectedByte ? Colors.white24 : null),
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          color: color,
          fontFamily: 'monospace',
          fontSize: 12.5,
          height: 1.35,
        ),
      ),
    );
  }

  String _kind(_TypeSpan type) =>
      typeCodeName(widget.document.types.code(type.row));

  String _label(_TypeSpan type) => widget.document.typeLabel(type.row);

  String _extra(_TypeSpan type) {
    final types = widget.document.types;
    return switch (LwTypeShape.of(types.shape(type.row))) {
      LwTypeShape.typeEnum => '${types.textsCount(type.row)} items',
      LwTypeShape.typeCluster => '${types.wordsCount(type.row)} members',
      LwTypeShape.typeEmpty ||
      LwTypeShape.typeNumeric ||
      LwTypeShape.typeString ||
      LwTypeShape.typeArray ||
      LwTypeShape.typeFunction ||
      LwTypeShape.typeMeasure ||
      LwTypeShape.typeRefnum ||
      LwTypeShape.typePointer ||
      LwTypeShape.typeTypedef ||
      LwTypeShape.typePoly ||
      LwTypeShape.typeTag ||
      LwTypeShape.typeOther ||
      LwTypeShape.typeBlock ||
      LwTypeShape.typeBlockOf ||
      LwTypeShape.typeHolder ||
      LwTypeShape.typeMap ||
      LwTypeShape.typeUnit => '',
    };
  }

  Widget _typeRow(int i) {
    final type = _types[i];
    final selected = i == _selected;
    final extra = _extra(type);
    final label = _label(type);
    return GestureDetector(
      key: ValueKey('vctp-type-$i'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _select(i, byteOffset: type.offset),
      child: Container(
        color: selected ? spanColorObject.withValues(alpha: 0.18) : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Text(
                '#$i',
                style: const TextStyle(
                  color: Colors.grey,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ),
            SizedBox(
              width: 34,
              child: Text(
                '0x${widget.document.types.code(type.row).toRadixString(16).padLeft(2, '0')}',
                style: const TextStyle(
                  color: Colors.grey,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: _kind(type)),
                    if (label.isNotEmpty)
                      TextSpan(
                        text: "  '$label'",
                        style: const TextStyle(color: Color(0xFF4C8C4C)),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            if (extra.isNotEmpty)
              Text(
                extra,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detail(_TypeSpan type) {
    final index = _types.indexOf(type);
    final doc = widget.document;
    final info = lwDescribeTable(LwTable.types);
    final label = _label(type);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0x33FFFFFF))),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Descriptor #$index · ${_kind(type)}'
            '${label.isNotEmpty ? " '$label'" : ''}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'bytes 0x${type.offset.toRadixString(16)}..'
            '0x${(type.offset + type.length - 1).toRadixString(16)} · '
            '${type.length} B',
            style: const TextStyle(color: Colors.grey, fontSize: 11),
          ),
          if (_selectedByte >= 0) ...[
            const SizedBox(height: 6),
            Text(
              'Byte 0x${_selectedByte.toRadixString(16)}: +${_selectedByte - type.offset} into the descriptor',
              style: const TextStyle(fontSize: 12),
            ),
          ],
          const SizedBox(height: 6),
          for (final (f, field) in info.fields.indexed)
            Text(
              '${field.name}: ${fieldValueText(doc, doc.types, type.row, field, f)}  — ${field.doc}',
              style: const TextStyle(fontSize: 11),
            ),
        ],
      ),
    );
  }
}

const double _kRowHeight = 20;
const double _kTypeRowHeight = 28;
