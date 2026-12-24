import 'package:flutter/services.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'byte_map.dart';
import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'vi_icon.dart';

typedef HexPlace = ({int extent, int byte});

const Color _undecoded = Color(0xFFE57373);
const Color _decoded = Color(0xFF7EB0F0);
const Color _decodedAlternate = Color(0xFF5FD0C0);
const Color _noRow = Color(0xFF8A8A8A);
const int _bytesPerRow = 16;
const int _crumbHead = 2;
const int _crumbTail = 3;
const double _sideWidth = 260;
const double _iconScale = 4;
const double _rowHeight = 20;
const double _labelWidth = 96;

String sizeText(int n) =>
    n >= 1024 ? '${(n / 1024).toStringAsFixed(1)} KB' : '$n B';

String _hex(int n) => '0x${n.toRadixString(16)}';

String _bytes(int n) => '$n byte${n == 1 ? '' : 's'} (${_hex(n)})';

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
  late final DocumentMap _map;
  late int _section;
  late HexPlace _place;
  late final Set<int> _faulted;
  Color _accent = Colors.blue;
  Color _secondary = Colors.grey;

  LwDocument get _doc => widget.document;

  @override
  void initState() {
    super.initState();
    _map = DocumentMap.of(_doc);
    _faulted = {
      for (var f = 0; f < _doc.faults.length; f++) _doc.faults.section(f),
    };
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

  void _goRecord(int record) {
    final e = _doc.extentOf(LwTable.records, record);
    if (e != lwNone) go((extent: e, byte: -1));
  }

  void _goByte(int at) {
    final e = _map.innermost(at);
    if (e >= 0) go((extent: e, byte: at));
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
      final offset = _hexScroll.offset;
      final bottom =
          offset + _hexScroll.position.viewportDimension - 4 * _rowHeight;
      if (before != _section || target < offset || target > bottom) {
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

  void _goBack() => setState(() {
    _forward.add(_place);
    _show(_back.removeLast());
  });

  void _goForward() => setState(() {
    _back.add(_place);
    _show(_forward.removeLast());
  });

  void _nextUndecoded() {
    final at = _at(_place);
    final i = _map.nextUndecoded(at < 0 ? _map.bodies[_section].start - 1 : at);
    if (i >= 0) _goByte(_doc.undecodedRanges.at(i));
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
              Expanded(child: _detail(context)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topBar(BuildContext context) {
    var bytes = 0, undecoded = 0;
    for (var s = 0; s < _doc.sections.length; s++) {
      if (_doc.sections.bodyTable(s) == LwTable.file) continue;
      bytes += _map.bodies[s].end - _map.bodies[s].start;
      undecoded += _map.undecodedIn(s);
    }
    final faults = _doc.faults.length;
    return Row(
      children: [
        IconButton(
          key: const Key('back'),
          tooltip: 'Back',
          onPressed: _back.isEmpty ? null : _goBack,
          icon: const Icon(Icons.arrow_back, size: 20),
        ),
        IconButton(
          key: const Key('forward'),
          tooltip: 'Forward',
          onPressed: _forward.isEmpty ? null : _goForward,
          icon: const Icon(Icons.arrow_forward, size: 20),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${sizeText(bytes)} in ${_doc.sections.length} sections · '
            '${_decodedShare(bytes, undecoded)} decoded'
            '${faults == 0 ? '' : ' · $faults fault${faults == 1 ? '' : 's'}'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: _secondary),
          ),
        ),
        if (_doc.undecodedRanges.length > 0)
          TextButton.icon(
            key: const Key('next-undecoded'),
            onPressed: _nextUndecoded,
            icon: const Icon(Icons.skip_next, size: 20, color: _undecoded),
            label: const Text('Next undecoded'),
          ),
        const SizedBox(width: 8),
        SizedBox(
          width: 220,
          child: TextField(
            key: const Key('go-to'),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'oid 12, 0x1f0 or BDHb',
            ),
            style: const TextStyle(fontSize: 12),
            onSubmitted: (q) => _goTo(context, q.trim()),
          ),
        ),
        IconButton(
          key: const Key('copy'),
          tooltip: 'Copy the selected bytes as hex',
          onPressed: () => _copySelection(context),
          icon: const Icon(Icons.copy, size: 18),
        ),
      ],
    );
  }

  static String _decodedShare(int bytes, int undecoded) => bytes == 0
      ? '100%'
      : '${(1000 * (bytes - undecoded) ~/ bytes / 10).toStringAsFixed(1)}%';

  List<(String, int)> _crumbs() {
    final out = <(String, int)>[];
    for (final x in _map.chain(_place.extent)) {
      if (_doc.extents.table(x) == LwTable.records) {
        final record = _doc.extents.row(x);
        final objects = [
          for (
            var o = _map.objectOf(record);
            o != lwNone;
            o = _doc.objects.parent(o)
          )
            o,
        ].reversed;
        for (final o in objects) {
          out.add((
            _map.objectLabel(o),
            _doc.extentOf(LwTable.records, _doc.objects.record(o)),
          ));
        }
        if (_map.opensObject(record)) continue;
      }
      out.add((_map.rowLabel(x), x));
    }
    return out;
  }

  Widget _breadcrumb() {
    final all = _crumbs();
    final cut = all.length > _crumbHead + _crumbTail + 1;
    final steps = cut
        ? [...all.take(_crumbHead), ...all.skip(all.length - _crumbTail)]
        : all;
    final at = _place.byte;
    final s = at < 0 ? -1 : _map.sectionAt(at);
    return Wrap(
      key: const Key('breadcrumb'),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, (label, x)) in steps.indexed) ...[
          if (i > 0)
            Text(
              cut && i == _crumbHead ? '  ›  …  ›  ' : '  ›  ',
              style: TextStyle(fontSize: 12, color: _secondary),
            ),
          InkWell(
            onTap: x == lwNone ? null : () => go((extent: x, byte: -1)),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: i == steps.length - 1 ? null : _accent,
                fontWeight: i == steps.length - 1 ? FontWeight.bold : null,
              ),
            ),
          ),
        ],
        if (s >= 0)
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(
              'byte ${_hex(at - _map.bodies[s].start)}',
              style: TextStyle(fontSize: 12, color: _secondary),
            ),
          ),
      ],
    );
  }

  bool _flagged(int s) =>
      _map.undecodedIn(s) > 0 ||
      _doc.sections.bodyTable(s) == LwTable.opaques ||
      _faulted.contains(s);

  Widget _sectionList() => ListView.builder(
    itemCount: _doc.sections.length,
    itemBuilder: (context, s) => InkWell(
      key: Key('section-$s'),
      onTap: () => go(_headPlace(s)),
      child: Container(
        color: s == _section ? _accent.withValues(alpha: 0.16) : null,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _map.sectionLabel(s),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            if (_flagged(s))
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(right: 6),
                decoration: const BoxDecoration(
                  color: _undecoded,
                  shape: BoxShape.circle,
                ),
              ),
            Text(
              sizeText(_map.bodies[s].end - _map.bodies[s].start),
              style: TextStyle(fontSize: 11, color: _secondary),
            ),
          ],
        ),
      ),
    ),
  );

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
    final whole = sel.start <= body.start && sel.end >= body.end;
    return Container(
      width: _rowWidth + 12,
      color: const Color(0xFF1E1E1E),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Wrap(
              spacing: 12,
              children: [
                _legend(const [_decoded, _decodedAlternate], 'decoded'),
                _legend(const [_undecoded], 'undecoded'),
                _legend(const [_noRow], 'in no row'),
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
                itemBuilder: (context, line) => _hexLine(
                  body.start,
                  body.end,
                  line,
                  whole ? (start: -1, end: -1) : sel,
                  _place.byte,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _legend(List<Color> colors, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final color in colors) Container(width: 8, height: 8, color: color),
      const SizedBox(width: 4),
      Text(
        label,
        style: const TextStyle(fontSize: 11, color: Color(0xFFBBBBBB)),
      ),
    ],
  );

  Color _byteColor(int at, int e) {
    if (_map.undecodedAt(at) >= 0) return _undecoded;
    if (e < 0 || _doc.extents.table(e) == LwTable.sections) return _noRow;
    return e.isEven ? _decoded : _decodedAlternate;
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
      if (at >= end) break;
      final color = _byteColor(at, _map.innermost(at));
      final selected = at >= sel.start && at < sel.end;
      final byte = image[at];
      final background = selected ? _accent.withValues(alpha: 0.3) : null;
      final style = TextStyle(
        color: color,
        fontFamily: 'monospace',
        fontSize: 12.5,
        height: 1.35,
      );
      cells.add(
        Container(
          width: _cellW,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            border: at == cursor ? Border.all(color: Colors.white) : null,
          ),
          child: Text(byte.toRadixString(16).padLeft(2, '0'), style: style),
        ),
      );
      ascii.add(
        Container(
          width: _asciiW,
          alignment: Alignment.center,
          color: background,
          child: Text(
            byte >= 0x20 && byte < 0x7f ? String.fromCharCode(byte) : '·',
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
        if (at != null && at < end) _goByte(at);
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
          SizedBox(
            width: _bytesPerRow * _cellW,
            child: Row(children: cells),
          ),
          const SizedBox(width: _gap),
          ...ascii,
        ],
      ),
    );
  }

  Widget _kv(String label, String value, {VoidCallback? onTap}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _labelWidth,
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, color: _secondary),
          ),
        ),
        Expanded(
          child: onTap == null
              ? SelectableText(value, style: const TextStyle(fontSize: 12.5))
              : InkWell(
                  onTap: onTap,
                  child: Text(
                    value,
                    style: TextStyle(fontSize: 12.5, color: _accent),
                  ),
                ),
        ),
      ],
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 2),
    child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
  );

  Widget _detail(BuildContext context) {
    final e = _map.rowExtent(_place.extent);
    if (e < 0) return const SizedBox.shrink();
    final table = _doc.extents.table(e)!;
    final row = _doc.extents.row(e);
    final body = _map.bodies[_section].start;
    final chain = _map.chain(e).reversed;
    final record = [
      for (final x in chain)
        if (_doc.extents.table(x) == LwTable.records) _doc.extents.row(x),
    ].firstOrNull;
    final object = record == null ? lwNone : _map.objectOf(record);
    final undecoded = _place.byte < 0 ? -1 : _map.undecodedAt(_place.byte);
    final head =
        table == LwTable.sections ||
        _doc.sections.bodyTable(_section) == table &&
            _doc.sections.body(_section) == row;
    return ListView(
      key: const Key('detail'),
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          _map.rowLabel(e),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        _kv(
          'bytes',
          '${_bytes(_map.ends[e] - _map.starts[e])} at ${_hex(_map.starts[e] - body)}',
        ),
        if (undecoded >= 0)
          _kv('undecoded', _doc.undecodedRanges.why(undecoded).name),
        for (final x in chain)
          if (_rowFacts(_doc.extents.table(x)!, _doc.extents.row(x))
              case final facts when facts.isNotEmpty) ...[
            if (x != e) _heading(_map.rowLabel(x)),
            ...facts,
          ],
        if (object != lwNone) ..._objectFacts(object),
        if (head)
          ..._sectionFacts(context, table == LwTable.sections ? row : _section),
      ],
    );
  }

  List<Widget> _rowFacts(LwTable table, int row) {
    final doc = _doc;
    switch (table) {
      case LwTable.records when _map.opensObject(row):
        return const [];
      case LwTable.records:
        final r = doc.records;
        final attribute = _map.attributeOf(row);
        return [
          _kv(
            'id',
            '${_hex(r.id(row))}${attribute == null ? '' : ' ${attribute.name}'}',
          ),
          _kv('shape', r.shape(row).name),
          if (r.shape(row) == LwRecordShape.number)
            _kv('value', '${r.value(row)} (${_hex(r.value(row))})'),
        ];
      case LwTable.texts:
        return [_kv('text', doc.text(doc.texts.text(row)))];
      case LwTable.versions:
        final v = lwVersionNumbers(doc.versions.version(row));
        final info = doc.versions.infoText(row);
        return [
          _kv('version', versionText(v.major, v.minor, v.patch)),
          _kv('text', doc.text(doc.versions.versionText(row))),
          if (!info.isEmpty) _kv('info', doc.text(info)),
        ];
      case LwTable.saveRecords:
        final s = doc.saveRecords;
        final v = lwVersionNumbers(s.version(row));
        return [
          _kv('version', versionText(v.major, v.minor, v.patch)),
          if (s.kind(row) case final kind?) _kv('kind', kind.name),
          if (s.executionSystem(row) case final system?)
            _kv('execution', system.name),
          if (s.priority(row) case final priority?)
            _kv('priority', priority.name),
        ];
      case LwTable.types:
        return [
          _kv('type code', typeCodeName(doc.types.code(row))),
          if (doc.typeLabel(row) case final label when label.isNotEmpty)
            _kv('label', label),
        ];
      case LwTable.links:
        final paths = doc.linkPaths.rowsByLink(row);
        final name = doc.linkName(row);
        return [
          _kv('kind', lwFourccText(doc.links.kind(row))),
          if (name.isNotEmpty) _kv('name', name.join(' : ')),
          for (var p = paths.first; p < paths.first + paths.count; p++)
            _kv(
              'path',
              '${doc.linkPaths.pathBase(p).name}: ${doc.linkPaths.components(p).join('/')}',
            ),
        ];
      case LwTable.icons:
        final icon = iconAt(doc, row);
        if (icon == null) return const [];
        return [
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox.square(
              dimension: ViIcon.width * _iconScale,
              child: CustomPaint(painter: LegacyIconPainter(icon)),
            ),
          ),
        ];
      default:
        return const [];
    }
  }

  List<Widget> _objectFacts(int o) {
    final objects = _doc.objects;
    final parent = objects.parent(o);
    return [
      _heading('Object'),
      _kv('oid', '${objects.oid(o)}'),
      _kv('class', _doc.className(o)),
      _kv('heap', objects.heap(o).name),
      if (parent != lwNone)
        _kv(
          'parent',
          _map.objectLabel(parent),
          onTap: () => _goRecord(objects.record(parent)),
        ),
      if (objects.hasBounds(o))
        _kv(
          'bounds',
          '(${objects.boundsLeft(o)}, ${objects.boundsTop(o)}) – '
              '(${objects.boundsRight(o)}, ${objects.boundsBottom(o)})',
        ),
      if (objects.carriesBasis(o) != LwCarriesBasis.unknown)
        _kv('carries', typeCodeName(objects.carries(o))),
    ];
  }

  List<Widget> _sectionFacts(BuildContext context, int s) {
    final doc = _doc;
    final sections = doc.sections;
    final tag = sections.tag(s);
    final coverage = doc.coverages.rowsBySection(s);
    final length = _map.bodies[s].end - _map.bodies[s].start;
    final undecoded = _map.undecodedIn(s);
    return [
      _heading('Section'),
      _kv('tag', lwFourccText(tag)),
      if (tagDoc(tag) case final about?) _kv('about', about),
      _kv('id', '${sections.id(s)}'),
      if (!sections.name(s).isEmpty) _kv('name', doc.text(sections.name(s))),
      _kv('body', _bytes(length)),
      if (coverage.count > 0)
        _kv(
          'stored',
          sections.compressed(s)
              ? 'zlib, ${_bytes(doc.coverages.storedLen(coverage.first))} at ${_hex(doc.coverages.storedAt(coverage.first))}'
              : 'at ${_hex(doc.coverages.storedAt(coverage.first))}',
        ),
      _kv(
        'decoded',
        sections.bodyTable(s) == LwTable.opaques
            ? 'no: the reader does not read this section'
            : undecoded == 0
            ? 'all'
            : '${_decodedShare(length, undecoded)}, ${_bytes(undecoded)} undecoded',
      ),
      for (var f = 0; f < doc.faults.length; f++)
        if (doc.faults.section(f) == s)
          _kv(
            'fault',
            '${doc.faults.reason(f).name} at ${_hex(doc.faults.at(f))}',
            onTap: () => _goByte(_map.bodies[s].start + doc.faults.at(f)),
          ),
      if (sections.bodyTable(s) == LwTable.file)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('open-nested'),
              onPressed: () => _openNested(context, s),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Inspect the file inside'),
            ),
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

  void _copySelection(BuildContext context) {
    final sel = _selection();
    final body = _map.bodies[_section];
    final (start, end) = sel.start < 0
        ? (body.start, body.end)
        : (sel.start, sel.end);
    final hex = [
      for (final byte in Uint8List.sublistView(_map.image, start, end))
        byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    Clipboard.setData(ClipboardData(text: hex));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Copied ${_bytes(end - start)} as hex'),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
