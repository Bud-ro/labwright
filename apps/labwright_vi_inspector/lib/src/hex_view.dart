import 'package:flutter/services.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'byte_map.dart';
import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'vi_icon.dart';

typedef HexPlace = ({int extent, int byte});

enum SectionOrder {
  file('file order'),
  size('size'),
  undecoded('undecoded bytes'),
  share('undecoded share');

  const SectionOrder(this.label);
  final String label;
}

const Color _undecoded = Color(0xFFE57373);
const List<Color> _tablePalette = [
  Color(0xFF5C9BD6),
  Color(0xFF2BB8A8),
  Color(0xFFD08BB0),
  Color(0xFF9E7BE0),
  Color(0xFF6FCF6F),
  Color(0xFF49C4D8),
  Color(0xFFC9B458),
  Color(0xFF8FA8C8),
];
const Color _outside = Color(0xFF6E6E6E);
const int _bytesPerRow = 16;
const int _crumbHead = 2;
const int _crumbTail = 3;
const double _sideWidth = 300;
const double _iconPreviewSize = 128;
const double _rowHeight = 20;

String sizeText(int n) =>
    n >= 1024 ? '${(n / 1024).toStringAsFixed(1)} KB' : '$n B';

String shareText(int part, int total) =>
    total == 0 ? '0%' : '${(100 * part / total).toStringAsFixed(1)}%';

class BlockHexView extends StatefulWidget {
  BlockHexView({super.key, required this.document, this.section = 0});

  final LwDocument document;
  final int section;

  @override
  State<BlockHexView> createState() => _BlockHexViewState();
}

class _BlockHexViewState extends State<BlockHexView> {
  final _hexScroll = ScrollController();
  final _back = <HexPlace>[];
  final _forward = <HexPlace>[];
  late DocumentMap _map;
  late Set<int> _undecodedExtents;
  late int _section;
  late HexPlace _place;
  Color _accent = Colors.blue;
  Color _secondary = Colors.grey;
  SectionOrder _order = SectionOrder.file;

  LwDocument get _doc => widget.document;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(BlockHexView old) {
    super.didUpdateWidget(old);
    if (!identical(old.document, widget.document) ||
        old.section != widget.section) {
      _back.clear();
      _forward.clear();
      _open();
    }
  }

  void _open() {
    _map = DocumentMap.of(_doc);
    _undecodedExtents = {for (final r in _map.ranges) r.extent};
    _section = widget.section;
    _place = _headPlace(widget.section);
  }

  HexPlace _headPlace(int section) {
    final table = _doc.sections.bodyTable(section);
    final body = table == null || table == LwTable.file
        ? lwNone
        : _doc.extentOf(table, _doc.sections.body(section));
    final e = body == lwNone ? _doc.extentOf(LwTable.sections, section) : body;
    return (extent: e == lwNone ? -1 : e, byte: -1);
  }

  @override
  void dispose() {
    _hexScroll.dispose();
    super.dispose();
  }

  int _at(HexPlace place) => place.byte >= 0
      ? place.byte
      : place.extent < 0
      ? -1
      : _map.starts[place.extent];

  void go(HexPlace place) {
    setState(() {
      _back.add(_place);
      _forward.clear();
      _show(place);
    });
  }

  void _show(HexPlace place) {
    _place = place;
    final before = _section;
    final at = _at(place);
    if (at < 0) return;
    final s = _map.sectionAt(at);
    if (s >= 0) _section = s;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_hexScroll.hasClients) return;
      final line = (at - _map.bodies[_section].start) ~/ _bytesPerRow;
      final target = (line * _rowHeight - 3 * _rowHeight).clamp(
        0.0,
        _hexScroll.position.maxScrollExtent,
      );
      if (before != _section) {
        _hexScroll.jumpTo(target);
      } else if ((target - _hexScroll.offset).abs() > 40 * _rowHeight ||
          target < _hexScroll.offset ||
          target >
              _hexScroll.offset +
                  _hexScroll.position.viewportDimension -
                  4 * _rowHeight) {
        _hexScroll.jumpTo(target);
      }
    });
  }

  static final _oid = RegExp(r'^oid\s+(\d+)$');
  static final _offset = RegExp(r'^(0x[0-9a-fA-F]+|\d+)$');

  void _goTo(BuildContext context, String q) {
    if (q.isEmpty) return;
    final place = _find(q);
    if (place == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('Nothing found for "$q"'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    go(place);
  }

  HexPlace? _find(String q) {
    final doc = _doc;
    if (_oid.firstMatch(q) case final m?) {
      final oid = int.parse(m[1]!);
      for (var o = 0; o < doc.objects.length; o++) {
        if (doc.objects.oid(o) != oid) continue;
        final record = doc.extentOf(LwTable.records, doc.objects.record(o));
        return record == lwNone ? null : (extent: record, byte: -1);
      }
      return null;
    }
    if (_offset.hasMatch(q)) {
      final body = _map.bodies[_section];
      final at =
          body.start +
          (q.startsWith('0x')
              ? int.parse(q.substring(2), radix: 16)
              : int.parse(q));
      final e = at < body.end ? _map.innermost(at) : -1;
      return e < 0 ? null : (extent: e, byte: at);
    }
    for (var s = 0; s < doc.sections.length; s++) {
      if (doc.sectionTag(s) == q) return _headPlace(s);
    }
    return null;
  }

  int _cursor() => switch (_at(_place)) {
    -1 => _map.bodies[_section].start - 1,
    final at => at,
  };

  void _goBack() => setState(() {
    _forward.add(_place);
    _show(_back.removeLast());
  });

  void _goForward() => setState(() {
    _back.add(_place);
    _show(_forward.removeLast());
  });

  void _nextUndecoded() {
    final i = _map.nextRange(_cursor());
    if (i < 0) return;
    final r = _map.ranges[i];
    go((extent: r.extent, byte: r.start));
  }

  ({int start, int end}) _selection() {
    final e = _place.extent;
    if (e < 0) return (start: -1, end: -1);
    return (start: _map.starts[e], end: _map.ends[e]);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _accent = scheme.primary;
    _secondary = scheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topBar(context),
        const SizedBox(height: 4),
        _breadcrumb(),
        const Divider(height: 8),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: _sideWidth, child: _sectionList()),
              const VerticalDivider(width: 1),
              _hexPane(),
              const VerticalDivider(width: 1),
              Expanded(child: _rowDetail(context)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topBar(BuildContext context) {
    final undecoded = _map.tallies.fold(0, (s, t) => s + t.undecoded);
    final bytes = _map.tallies.fold(0, (s, t) => s + t.bytes);
    return Row(
      children: [
        IconButton(
          key: const Key('back'),
          tooltip: 'Back',
          visualDensity: VisualDensity.compact,
          onPressed: _back.isEmpty ? null : _goBack,
          icon: const Icon(Icons.arrow_back, size: 18),
        ),
        IconButton(
          key: const Key('forward'),
          tooltip: 'Forward',
          visualDensity: VisualDensity.compact,
          onPressed: _forward.isEmpty ? null : _goForward,
          icon: const Icon(Icons.arrow_forward, size: 18),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Tooltip(
            message:
                '${sizeText(bytes)} of section bodies, ${sizeText(undecoded)} undecoded, '
                '${_doc.faults.length} faults',
            child: Text(
              '${sizeText(bytes)} · ${shareText(undecoded, bytes)} undecoded'
              '${_doc.faults.length == 0 ? '' : ' · ${_doc.faults.length} faults'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: _secondary),
            ),
          ),
        ),
        IconButton(
          key: const Key('next-undecoded'),
          tooltip: 'Next undecoded',
          visualDensity: VisualDensity.compact,
          onPressed: _map.ranges.isEmpty ? null : _nextUndecoded,
          icon: const Icon(Icons.skip_next, size: 18, color: _undecoded),
        ),
        SizedBox(
          width: 220,
          child: TextField(
            key: const Key('go-to'),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'go to: oid 12, 0x1f0, BDHb',
            ),
            style: const TextStyle(fontSize: 12),
            onSubmitted: (q) => _goTo(context, q.trim()),
          ),
        ),
        _copyMenu(context, _section),
      ],
    );
  }

  Widget _breadcrumb() {
    final all = [
      for (final x in _map.chain(_place.extent))
        if (_doc.extents.fieldIndex(x) == lwNoField) x,
    ];
    final cut = all.length > _crumbHead + _crumbTail + 1;
    final steps = cut
        ? [...all.take(_crumbHead), ...all.skip(all.length - _crumbTail)]
        : all;
    final at = _place.byte;
    return Wrap(
      key: const Key('breadcrumb'),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, x) in steps.indexed) ...[
          if (i > 0)
            Text(
              cut && i == _crumbHead ? '  ›  …  ›  ' : '  ›  ',
              style: TextStyle(fontSize: 12, color: _secondary),
            ),
          InkWell(
            onTap: () => go((extent: x, byte: -1)),
            child: Text(
              _map.rowLabel(x),
              style: TextStyle(
                fontSize: 12,
                color: i == steps.length - 1 ? null : _accent,
                fontWeight: i == steps.length - 1 ? FontWeight.bold : null,
              ),
            ),
          ),
        ],
        if (at >= 0)
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Tooltip(
              message:
                  'byte 0x${at.toRadixString(16)} of the inflated file'
                  '${_bodyOffset(at)}${_stored(at)}',
              child: Text(
                '@ 0x${at.toRadixString(16)}${_bodyOffset(at)}',
                style: TextStyle(fontSize: 11, color: _secondary),
              ),
            ),
          ),
      ],
    );
  }

  String _bodyOffset(int at) {
    final s = _map.sectionAt(at);
    return s < 0
        ? ''
        : ' · byte 0x${(at - _map.bodies[s].start).toRadixString(16)} of the section body';
  }

  String _stored(int at) {
    final s = _map.sectionAt(at);
    if (s < 0) return '';
    if (_doc.sections.compressed(s)) {
      return ' · compressed: the section is stored at 0x${_doc.coverages.storedAt(s).toRadixString(16)}'
          ' in ${sizeText(_doc.coverages.storedLen(s))}';
    }
    return ' · stored at ${_map.storedPlace(at)}';
  }

  List<SectionTally> _sortedTallies() {
    final list = [..._map.tallies];
    int share(SectionTally t) =>
        t.bytes == 0 ? 0 : (t.undecoded * 1000000) ~/ t.bytes;
    switch (_order) {
      case SectionOrder.file:
        break;
      case SectionOrder.size:
        list.sort((a, b) => b.bytes.compareTo(a.bytes));
      case SectionOrder.undecoded:
        list.sort((a, b) => b.undecoded.compareTo(a.undecoded));
      case SectionOrder.share:
        list.sort((a, b) => share(b).compareTo(share(a)));
    }
    return list;
  }

  Widget _sectionList() {
    final list = _sortedTallies();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Text(
                'Sections by ',
                style: TextStyle(fontSize: 12, color: _secondary),
              ),
              Expanded(
                child: DropdownButton<SectionOrder>(
                  key: const Key('section-order'),
                  value: _order,
                  isDense: true,
                  isExpanded: true,
                  style: const TextStyle(fontSize: 12),
                  onChanged: (o) => setState(() => _order = o ?? _order),
                  items: [
                    for (final o in SectionOrder.values)
                      DropdownMenuItem(value: o, child: Text(o.label)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) => _sectionTile(list[i]),
          ),
        ),
      ],
    );
  }

  Widget _sectionTile(SectionTally t) {
    final s = t.section;
    final doc = tagDoc(_doc.sections.tag(s));
    final selected = s == _section;
    final opaque = _doc.sections.bodyTable(s) == LwTable.opaques;
    final flagged = t.undecoded > 0 || opaque || t.faults > 0;
    final note = [
      if (opaque) 'opaque',
      if (t.undecoded > 0)
        'undecoded ${sizeText(t.undecoded)} · ${shareText(t.undecoded, t.bytes)}'
            '${_doc.sections.bodyTable(s) == LwTable.file ? ' in the file inside' : ''}',
      if (t.faults > 0) '${t.faults} fault${t.faults == 1 ? '' : 's'}',
    ].join(' · ');
    return InkWell(
      key: Key('section-$s'),
      onTap: () => go(_headPlace(s)),
      child: Container(
        color: selected ? _accent.withValues(alpha: 0.16) : null,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _map.sectionLabel(s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
                if (flagged)
                  Tooltip(
                    message: note,
                    child: Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: const BoxDecoration(
                        color: _undecoded,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                Text(
                  sizeText(t.bytes),
                  style: TextStyle(fontSize: 11, color: _secondary),
                ),
              ],
            ),
            if (selected && doc != null)
              Text(
                docSummary(doc),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: _secondary),
              ),
            if (selected && flagged)
              Text(note, style: TextStyle(fontSize: 11, color: _secondary)),
          ],
        ),
      ),
    );
  }

  static const _offW = 66.0;
  static const _cellW = 21.0;
  static const _asciiW = 9.0;
  static const _gap = 14.0;
  static const _rowWidth =
      _offW + _bytesPerRow * _cellW + _gap + _bytesPerRow * _asciiW;

  Widget _hexPane() {
    final body = _map.bodies[_section];
    final lines = (body.end - body.start + _bytesPerRow - 1) ~/ _bytesPerRow;
    final sel = _selection();
    return Container(
      width: _rowWidth + 12,
      color: const Color(0xFF1E1E1E),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Wrap(
              spacing: 10,
              children: [
                _legend(_undecoded, 'undecoded'),
                _legend(_tablePalette.first, 'decoded'),
                _legend(_outside, 'framing'),
              ],
            ),
          ),
          Expanded(
            child: Scrollbar(
              controller: _hexScroll,
              thumbVisibility: true,
              child: ListView.builder(
                key: const Key('hex'),
                controller: _hexScroll,
                itemCount: lines,
                itemExtent: _rowHeight,
                itemBuilder: (context, line) =>
                    _hexLine(body.start, body.end, line, sel, _place.byte),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 8, color: color),
      const SizedBox(width: 4),
      Text(
        label,
        style: const TextStyle(fontSize: 10.5, color: Color(0xFFAAAAAA)),
      ),
    ],
  );

  Color _byteColor(int e) {
    if (e < 0) return _outside;
    if (_undecodedExtents.contains(e)) return _undecoded;
    final table = _doc.extents.table(e);
    final base = _tablePalette[(table?.index ?? 0) % _tablePalette.length];
    return e.isEven ? base : Color.lerp(base, Colors.white, 0.35)!;
  }

  Widget _hexLine(
    int start,
    int end,
    int line,
    ({int start, int end}) sel,
    int cursor,
  ) {
    final base = start + line * _bytesPerRow;
    const asciiStart = _offW + _bytesPerRow * _cellW + _gap;
    final cells = <Widget>[], ascii = <Widget>[];
    final image = _map.image;
    for (var i = 0; i < _bytesPerRow; i++) {
      final at = base + i;
      if (at >= end) {
        cells.add(const SizedBox(width: _cellW));
        ascii.add(const SizedBox(width: _asciiW));
        continue;
      }
      final e = _map.innermost(at);
      final color = _byteColor(e);
      final selected = at >= sel.start && at < sel.end;
      final byte = image[at];
      final background = selected ? color.withValues(alpha: 0.32) : null;
      final border = at == cursor ? Border.all(color: Colors.white) : null;
      final style = TextStyle(
        color: selected ? Colors.white : color,
        fontFamily: 'monospace',
        fontSize: 12.5,
        height: 1.35,
      );
      cells.add(
        Container(
          width: _cellW,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: background, border: border),
          child: Text(
            byte.toRadixString(16).padLeft(2, '0'),
            maxLines: 1,
            style: style,
          ),
        ),
      );
      ascii.add(
        Container(
          width: _asciiW,
          alignment: Alignment.center,
          color: background,
          child: Text(
            byte >= 0x20 && byte < 0x7f ? String.fromCharCode(byte) : '·',
            maxLines: 1,
            style: style,
          ),
        ),
      );
    }
    return GestureDetector(
      key: Key('hex-line-$line'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (d) {
        final dx = d.localPosition.dx;
        int? at;
        if (dx >= _offW && dx < _offW + _bytesPerRow * _cellW) {
          at = base + (dx - _offW) ~/ _cellW;
        } else if (dx >= asciiStart &&
            dx < asciiStart + _bytesPerRow * _asciiW) {
          at = base + (dx - asciiStart) ~/ _asciiW;
        }
        if (at != null && at < end) _tapByte(at);
      },
      child: Row(
        children: [
          SizedBox(
            width: _offW,
            child: Text(
              '  ${(base - start).toRadixString(16).padLeft(6, '0')}',
              style: const TextStyle(
                color: Color(0xFF888888),
                fontFamily: 'monospace',
                fontSize: 12.5,
              ),
            ),
          ),
          ...cells,
          const SizedBox(width: _gap),
          ...ascii,
        ],
      ),
    );
  }

  void _tapByte(int at) {
    final e = _map.innermost(at);
    if (e >= 0) go((extent: e, byte: at));
  }

  Widget _linkText(String text, VoidCallback onTap, {Key? key}) => InkWell(
    key: key,
    onTap: onTap,
    child: Text(text, style: TextStyle(color: _accent, fontSize: 12.5)),
  );

  Widget _rowDetail(BuildContext context) {
    final doc = _doc;
    final e = _map.rowExtent(_place.extent);
    if (e < 0) return const SizedBox.shrink();
    final table = doc.extents.table(e)!;
    final row = doc.extents.row(e);
    final icon = table == LwTable.icons ? iconAt(doc, row) : null;
    return ListView(
      key: const Key('detail'),
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          _map.rowLabel(e),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        Text(
          'bytes 0x${_map.starts[e].toRadixString(16)} … 0x${_map.ends[e].toRadixString(16)} · ${sizeText(_map.ends[e] - _map.starts[e])}',
          style: TextStyle(fontSize: 11, color: _secondary),
        ),
        if (icon != null) ...[
          const SizedBox(height: 8),
          CustomPaint(
            size: const Size.square(_iconPreviewSize),
            painter: LegacyIconPainter(icon),
          ),
        ],
        ..._sectionExtras(context, table, row),
      ],
    );
  }

  List<Widget> _sectionExtras(BuildContext context, LwTable table, int row) {
    final doc = _doc;
    final int section;
    if (table == LwTable.sections) {
      section = row;
    } else if (doc.sections.bodyTable(_section) == table &&
        doc.sections.body(_section) == row) {
      section = _section;
    } else {
      return const [];
    }
    return [
      if (doc.sections.bodyTable(section) == LwTable.opaques)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'The reader does not read this section: undecoded',
            style: TextStyle(fontSize: 12),
          ),
        ),
      for (var f = 0; f < doc.faults.length; f++)
        if (doc.faults.section(f) == section)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Text(
                  'Fault: ${doc.faults.reason(f).name}',
                  style: const TextStyle(fontSize: 12, color: _undecoded),
                ),
                const SizedBox(width: 8),
                _linkText(
                  'at body byte 0x${doc.faults.at(f).toRadixString(16)}',
                  () {
                    final at = _map.bodies[section].start + doc.faults.at(f);
                    final e = _map.innermost(at);
                    if (e >= 0) go((extent: e, byte: at));
                  },
                ),
              ],
            ),
          ),
      if (doc.sections.bodyTable(section) == LwTable.file)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: OutlinedButton.icon(
            key: const Key('open-nested'),
            onPressed: () => _openNested(context, section),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('Inspect the file inside'),
          ),
        ),
    ];
  }

  void _openNested(BuildContext context, int section) {
    final inner = _doc.inner(section);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: BlockHexView(document: inner),
        ),
      ),
    );
  }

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

  Widget _copyMenu(BuildContext context, int section) {
    final body = _map.bodies[section];
    final bytes = Uint8List.sublistView(_map.image, body.start, body.end);
    final sel = _selection();
    final tag = _doc.sectionTag(section);
    return PopupMenuButton<int>(
      tooltip: 'Copy bytes',
      icon: const Icon(Icons.copy, size: 16),
      onSelected: (v) => switch (v) {
        0 => _copy(context, _hex(bytes), '$tag · ${bytes.length} B (hex)'),
        1 => _copy(
          context,
          _hex(bytes, spaced: true),
          '$tag · ${bytes.length} B (spaced hex)',
        ),
        _ when sel.start >= 0 => _copy(
          context,
          _hex(Uint8List.sublistView(_map.image, sel.start, sel.end)),
          'selection · ${sel.end - sel.start} B (hex)',
        ),
        _ => null,
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: 0, child: Text('Copy $tag as hex')),
        const PopupMenuItem(value: 1, child: Text('Copy as hex (spaced)')),
        if (sel.start >= 0)
          PopupMenuItem(
            value: 2,
            child: Text('Copy the selection (${sel.end - sel.start} B)'),
          ),
      ],
    );
  }
}
