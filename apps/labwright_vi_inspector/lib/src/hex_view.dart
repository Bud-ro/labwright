import 'package:flutter/services.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'vi_icon.dart';

class BlockHexView extends StatefulWidget {
  BlockHexView({super.key, required this.document, required this.section});

  final RsrcDocument document;

  final int section;

  @override
  State<BlockHexView> createState() => _BlockHexViewState();
}

const int _bytesPerRow = 16;
const int _attributeSpaceShift = 16;
const double _iconPreviewSize = 128;

Color _shapeColor(LwRecordShape shape) => switch (shape) {
  LwRecordShape.object => spanColorObject,
  LwRecordShape.list => spanColorGroup,
  LwRecordShape.number => spanColorAttr,
  LwRecordShape.bytes => spanColorString,
  LwRecordShape.reference => spanColorRef,
  LwRecordShape.token => spanColorOther,
};

Color _tableColor(LwTable table) => switch (table) {
  LwTable.records => spanColorOther,
  LwTable.opaques => spanColorUnframed,
  LwTable.types => spanColorContainer,
  LwTable.sections || LwTable.files => spanColorHeader,
  _ => spanColorRect,
};

final Map<int, String> _attributeNames = {
  for (var i = 0; i < LwCatalogue.attributes.length; i++)
    LwCatalogue.attributes.space(i) << _attributeSpaceShift |
        LwCatalogue.attributes.id(i): LwCatalogue.attributes.name(
      i,
    ),
};

final Map<int, String> _classNames = {
  for (var i = 0; i < LwCatalogue.classes.length; i++)
    LwCatalogue.classes.heap(i) << _attributeSpaceShift |
        LwCatalogue.classes.code(i): LwCatalogue.classes.name(
      i,
    ),
};

LwIdSpace _spaceOf(LwRecordShape shape, int form) => switch (shape) {
  LwRecordShape.bytes when LwRecordForm(form).has(LwRecordForm.opcode) =>
    LwIdSpace.opcode,
  LwRecordShape.number ||
  LwRecordShape.bytes ||
  LwRecordShape.object => LwIdSpace.attribute,
  LwRecordShape.reference => LwIdSpace.reference,
  LwRecordShape.list => LwIdSpace.list,
  LwRecordShape.token => LwIdSpace.token,
};

class _BlockHexViewState extends State<BlockHexView> {
  final _hexScroll = ScrollController();
  final _recScroll = ScrollController();
  late Uint8List _bytes;
  late List<SpanInfo> _records;
  late List<int> _byteToRecord;
  late Map<int, int> _objectOfRecord;
  int _undecoded = 0;
  int _selected = -1;

  RsrcDocument get _doc => widget.document;

  @override
  void initState() {
    super.initState();
    _buildModel();
  }

  @override
  void didUpdateWidget(BlockHexView old) {
    super.didUpdateWidget(old);
    if (!identical(old.document, widget.document) ||
        old.section != widget.section) {
      _selected = -1;
      _buildModel();
    }
  }

  void _buildModel() {
    final doc = _doc;
    final section = widget.section;
    _bytes = doc.sectionBody(section);
    final nested = doc.sections.bodyTable(section) == LwTable.files;
    _undecoded = section < doc.coverages.length
        ? doc.coverages.undecoded(section)
        : 0;
    _objectOfRecord = {
      for (var o = 0; o < doc.objects.length; o++) doc.objects.record(o): o,
    };
    final start = doc.bodyStart(section);
    final end = start + _bytes.length;
    final extents = doc.extents;
    final records = <SpanInfo>[];
    final open = <int>[];
    if (!nested) {
      for (var e = 0; e < extents.length; e++) {
        final at = extents.at(e);
        if (at < start || at + extents.len(e) > end) continue;
        final table = extents.table(e);
        if (table == null) continue;
        while (open.isNotEmpty && at >= open.last) {
          open.removeLast();
        }
        records.add(
          _spanOf(
            table,
            extents.row(e),
            at - start,
            extents.len(e),
            open.length,
            field: extents.fieldIndex(e),
          ),
        );
        open.add(at + extents.len(e));
      }
    }
    _records = records;
    _byteToRecord = List<int>.filled(_bytes.length, -1);
    for (var i = 0; i < _records.length; i++) {
      final record = _records[i];
      for (
        var b = record.offset;
        b < record.offset + record.length && b < _bytes.length;
        b++
      ) {
        _byteToRecord[b] = i;
      }
    }
  }

  SpanInfo _spanOf(
    LwTable table,
    int row,
    int offset,
    int length,
    int depth, {
    int field = lwNoField,
  }) {
    final doc = _doc;
    final info = lwDescribeTable(table);
    final rows = doc.rowsOf(table);
    if (field != lwNoField && field < info.fields.length) {
      final f = info.fields[field];
      return SpanInfo(
        offset: offset,
        length: length,
        depth: depth,
        color: _tableColor(table),
        title:
            '${'  ' * depth}${f.name} = ${fieldValueText(doc, rows, row, f, field)}',
        detail: f.doc,
      );
    }
    final detail = [
      for (final (f, field) in info.fields.indexed)
        '${field.name} = ${fieldValueText(doc, rows, row, field, f)}  — ${field.doc}',
    ].join('\n');
    if (table == LwTable.records) {
      final shape = LwRecordShape.of(doc.records.shape(row));
      final form = doc.records.form(row);
      final id = doc.records.id(row);
      final object = _objectOfRecord[row];
      final name = shape == LwRecordShape.object && object != null
          ? _classNames[doc.objects.heap(object) << _attributeSpaceShift |
                doc.records.extent(row)]
          : _attributeNames[_spaceOf(shape, form).value <<
                    _attributeSpaceShift |
                id];
      final value = switch (shape) {
        LwRecordShape.number => '${doc.records.value(row)}',
        LwRecordShape.object ||
        LwRecordShape.reference => 'oid ${doc.records.value(row)}',
        LwRecordShape.bytes => '${doc.records.extent(row)} B',
        LwRecordShape.list => '${doc.records.extent(row)} items',
        LwRecordShape.token => null,
      };
      return SpanInfo(
        offset: offset,
        length: length,
        depth: depth,
        color: _shapeColor(shape),
        title:
            '${'  ' * depth}${shape.name} 0x${id.toRadixString(16)}${name == null ? '' : ' $name'}',
        detail: detail,
        inlinePreview: value,
      );
    }
    return SpanInfo(
      offset: offset,
      length: length,
      depth: depth,
      color: _tableColor(table),
      title: '${'  ' * depth}${info.rowType} #$row',
      detail: '${info.doc}\n$detail',
    );
  }

  @override
  void dispose() {
    _hexScroll.dispose();
    _recScroll.dispose();
    super.dispose();
  }

  void _select(int recordIndex, {bool fromHex = false}) {
    setState(() => _selected = recordIndex);
    if (recordIndex < 0 || recordIndex >= _records.length) return;
    if (_hexScroll.hasClients) {
      final row = _records[recordIndex].offset ~/ _bytesPerRow;
      _hexScroll.animateTo(
        (row * _kRowHeight).clamp(0.0, _hexScroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
    if (fromHex && _recScroll.hasClients) {
      _recScroll.animateTo(
        (recordIndex * _kRecHeight - 80).clamp(
          0.0,
          _recScroll.position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _headPanel() {
    final doc = _doc;
    final section = widget.section;
    final table = doc.sections.bodyTable(section);
    if (table == null) return const SizedBox.shrink();
    final info = lwDescribeTable(table);
    final row = doc.sections.body(section);
    final icon = table == LwTable.icons ? iconAt(doc, row) : null;
    final rows = table == LwTable.files ? null : doc.rowsOf(table);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(info.rowType, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(
          info.doc,
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        if (tagDoc(doc.sections.tag(section)) case final tagText?) ...[
          const SizedBox(height: 4),
          Text(
            tagText,
            style: const TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
        const SizedBox(height: 8),
        if (icon != null) ...[
          CustomPaint(
            size: const Size.square(_iconPreviewSize),
            painter: LegacyIconPainter(icon),
          ),
          const SizedBox(height: 8),
        ],
        if (rows != null)
          for (final (f, field) in info.fields.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${field.name}: ${fieldValueText(doc, rows, row, field, f)}',
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    final bytes = _bytes;
    final rows = (bytes.length + _bytesPerRow - 1) ~/ _bytesPerRow;
    final tag = doc.sectionTag(widget.section);
    final compressed = doc.sections.compressed(widget.section) != 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Text(
                tag,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${_fmt(bytes.length)} ${compressed ? '(inflated)' : ''} · '
                  '${_records.isEmpty ? 'raw bytes (no rows)' : '${_records.length} rows'}'
                  ' · ${_fmt(_undecoded)} undecoded',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _undecoded > 0 ? Colors.orange : Colors.grey,
                    fontSize: 12,
                  ),
                ),
              ),
              _copyMenu(context, bytes),
            ],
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
                          itemBuilder: (context, row) => _hexRow(bytes, row),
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
                    Expanded(child: _headPanel()),
                    if (_records.isNotEmpty)
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Scrollbar(
                                controller: _recScroll,
                                thumbVisibility: true,
                                child: ListView.builder(
                                  controller: _recScroll,
                                  itemCount: _records.length,
                                  itemExtent: _kRecHeight,
                                  itemBuilder: (context, i) => _recordRow(i),
                                ),
                              ),
                            ),
                            if (_selected >= 0) _detail(_records[_selected]),
                          ],
                        ),
                      ),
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

  Widget _hexRow(List<int> bytes, int row) {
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
        if (off != null && off >= 0 && off < bytes.length) {
          final ri = _byteToRecord[off];
          if (ri >= 0) _select(ri, fromHex: true);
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
          for (var i = 0; i < 16; i++) _cell(bytes, base + i, hex: true),
          const SizedBox(width: _gap),
          for (var i = 0; i < 16; i++) _cell(bytes, base + i, hex: false),
        ],
      ),
    );
  }

  Widget _cell(List<int> bytes, int offset, {required bool hex}) {
    if (offset >= bytes.length) return SizedBox(width: hex ? _cellW : _asciiW);
    final ri = _byteToRecord[offset];
    final color = ri < 0 ? const Color(0xFF6E6E6E) : _records[ri].color;
    final sel = ri >= 0 && ri == _selected;
    final byte = bytes[offset];
    final text = hex
        ? bytes[offset].toRadixString(16).padLeft(2, '0')
        : (byte >= 0x20 && byte < 0x7f ? String.fromCharCode(byte) : '·');
    return Container(
      width: hex ? _cellW : _asciiW,
      alignment: Alignment.center,
      color: sel ? color.withValues(alpha: 0.30) : null,
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          color: sel ? Colors.white : color,
          fontFamily: 'monospace',
          fontSize: 12.5,
          height: 1.35,
        ),
      ),
    );
  }

  Widget _recordRow(int recordIndex) {
    final record = _records[recordIndex];
    final selected = recordIndex == _selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _select(recordIndex),
      child: Container(
        color: selected ? record.color.withValues(alpha: 0.18) : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: record.color,
                shape: BoxShape.circle,
              ),
            ),
            SizedBox(
              width: 54,
              child: Text(
                '@${record.offset.toRadixString(16)}',
                style: const TextStyle(
                  color: Colors.grey,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ),
            Expanded(
              child: Text(
                record.title,
                style: const TextStyle(fontSize: 12.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (record.inlinePreview != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  record.inlinePreview!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.grey,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            if (record.swatch != null)
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: record.swatch,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(color: Colors.black26),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detail(SpanInfo record) {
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
            record.title,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'offset 0x${record.offset.toRadixString(16)} · ${record.length} bytes',
            style: const TextStyle(color: Colors.grey, fontSize: 11),
          ),
          const SizedBox(height: 8),
          Text(record.detail, style: const TextStyle(fontSize: 12.5)),
          if (record.display != null) ...[
            const SizedBox(height: 10),
            record.display!,
          ],
        ],
      ),
    );
  }

  static String _fmt(int byteCount) => byteCount >= 1024
      ? '${(byteCount / 1024).toStringAsFixed(1)} KB'
      : '$byteCount B';

  static String _hex(List<int> bytes, {bool spaced = false}) => bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join(spaced ? ' ' : '');

  void _copy(BuildContext context, String text, String what) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Copied $what'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Widget _copyMenu(BuildContext context, Uint8List bytes) {
    final sel = (_selected >= 0 && _selected < _records.length)
        ? _records[_selected]
        : null;
    final tag = widget.document.sectionTag(widget.section);
    return PopupMenuButton<int>(
      tooltip: 'Copy bytes',
      icon: const Icon(Icons.copy, size: 16),
      onSelected: (v) {
        if (v == 0) {
          _copy(context, _hex(bytes), '$tag · ${bytes.length} B (hex)');
        } else if (v == 1) {
          _copy(
            context,
            _hex(bytes, spaced: true),
            '$tag · ${bytes.length} B (spaced hex)',
          );
        } else if (v == 2 && sel != null) {
          final end = (sel.offset + sel.length).clamp(0, bytes.length);
          _copy(
            context,
            _hex(bytes.sublist(sel.offset, end)),
            'record · ${end - sel.offset} B (hex)',
          );
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: 0, child: Text('Copy $tag as hex')),
        const PopupMenuItem(value: 1, child: Text('Copy as hex (spaced)')),
        if (sel != null)
          PopupMenuItem(
            value: 2,
            child: Text('Copy selected record (${sel.length} B)'),
          ),
      ],
    );
  }
}

const double _kRowHeight = 20;
const double _kRecHeight = 30;
