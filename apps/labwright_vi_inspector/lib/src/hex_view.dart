import 'package:flutter/services.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'byte_map.dart';
import 'image_clipboard.dart';
import 'images_view.dart';
import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'vi_icon.dart';

typedef _Node = ({int section, int object, int depth});

const Color _undecoded = Color(0xFFE57373);
const int _bytesPerRow = 16;
const double _sideWidth = 260;
const double _iconScale = 4;
const double _rowHeight = 20;
const double _labelWidth = 96;
const double _indent = 14;
const TextStyle _mono = TextStyle(
  fontFamily: monospace,
  fontSize: 12.5,
  height: 1.35,
);

final List<TextStyle> _byteStyles = [
  for (final c in ByteClass.values) _mono.copyWith(color: _color(c)),
];

Color _color(ByteClass c) => switch (c) {
  ByteClass.decoded => const Color(0xFF7EB0F0),
  ByteClass.outsideFields => const Color(0xFF5FD0C0),
  ByteClass.undecoded => _undecoded,
  ByteClass.nestedFile => const Color(0xFF8A8A8A),
};

String sizeText(int n) => n >= 1 << 20
    ? '${(n / (1 << 20)).toStringAsFixed(1)} MB'
    : n >= 1 << 10
    ? '${(n / (1 << 10)).toStringAsFixed(1)} KB'
    : '$n B';

String _hex(int n) => '0x${n.toUnsigned(32).toRadixString(16)}';

String _bytes(int n) => '$n byte${n == 1 ? '' : 's'} (${_hex(n)})';

class BlockHexView extends StatefulWidget {
  BlockHexView({
    super.key,
    required this.document,
    this.section = 0,
    this.clipboard = const SystemImageClipboard(),
  });

  final LwDocument document;
  final int section;
  final ImageClipboard clipboard;

  @override
  State<BlockHexView> createState() => _BlockHexViewState();
}

class _BlockHexViewState extends State<BlockHexView> {
  final _hexScroll = ScrollController();
  final _treeScroll = ScrollController();
  final _expanded = <int>{};
  late final DocumentMap _map;
  late final Set<int> _faulted;
  late int _section;
  int _selected = -1;
  int _cursor = -1;
  int _object = lwNone;
  List<_Node>? _nodes;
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
  }

  @override
  void dispose() {
    _hexScroll.dispose();
    _treeScroll.dispose();
    super.dispose();
  }

  List<_Node> get _visible => _nodes ??= [
    for (var s = 0; s < _doc.sections.length; s++) ...[
      (section: s, object: lwNone, depth: 0),
      if (_expanded.contains(~s))
        for (final o in _map.roots(s)) ..._subtree(s, o, 1),
    ],
  ];

  Iterable<_Node> _subtree(int s, int o, int depth) sync* {
    yield (section: s, object: o, depth: depth);
    if (!_expanded.contains(o)) return;
    for (final c in _map.children(o)) {
      yield* _subtree(s, c, depth + 1);
    }
  }

  void _toggle(int key) => setState(() {
    if (!_expanded.add(key)) _expanded.remove(key);
    _nodes = null;
  });

  void _place(int section, {int extent = -1, int cursor = -1}) {
    final jump = section != _section;
    final object = extent < 0 ? lwNone : _map.objectAt(extent);
    setState(() {
      _section = section;
      _selected = extent;
      _cursor = cursor;
      _object = object;
      if (object == lwNone) return;
      _expanded.add(~section);
      for (var p = _doc.objects.parent(object); p != lwNone;) {
        _expanded.add(p);
        p = _doc.objects.parent(p);
      }
      _nodes = null;
    });
    final body = _map.bodies[section].start;
    final at = cursor >= 0 ? cursor : (extent < 0 ? body : _map.starts[extent]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (jump || extent >= 0) {
        _scrollTo(_hexScroll, (at - body) ~/ _bytesPerRow, force: jump);
      }
      if (jump || object != lwNone) {
        _scrollTo(
          _treeScroll,
          _visible.indexWhere(
            (n) => n.section == section && n.object == object,
          ),
        );
      }
    });
  }

  static void _scrollTo(ScrollController c, int line, {bool force = false}) {
    if (!c.hasClients) return;
    final p = c.position, top = line * _rowHeight;
    if (force ||
        top < p.pixels ||
        top > p.pixels + p.viewportDimension - 4 * _rowHeight) {
      c.jumpTo((top - 3 * _rowHeight).clamp(0.0, p.maxScrollExtent));
    }
  }

  void _goByte(int at) {
    final s = _map.sectionAt(at), e = _map.innermost(at);
    if (s < 0) return;
    final element = e >= 0 && _doc.extents.table(e) != LwTable.sections;
    _place(s, extent: element ? e : -1, cursor: at);
  }

  void _nextUndecoded() {
    final i = _map.nextUndecoded(_cursor >= 0 ? _cursor : _range().start - 1);
    if (i >= 0) _goByte(_doc.undecodedRanges.at(i));
  }

  ({int start, int end}) _range() =>
      _selected < 0 ? _map.bodies[_section] : _map.span(_selected);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    _accent = scheme.primary;
    _secondary = scheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _topBar(context),
        const Divider(height: 8),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: _sideWidth, child: _tree()),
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

  bool _flagged(int s) =>
      _map.undecodedIn(s) > 0 ||
      _doc.sections.bodyTable(s) == LwTable.opaques ||
      _faulted.contains(s);

  Widget _tree() => ListView.builder(
    controller: _treeScroll,
    itemCount: _visible.length,
    itemExtent: _rowHeight,
    itemBuilder: (context, i) => _node(_visible[i]),
  );

  Widget _chevron(int key) => InkWell(
    key: Key('toggle-$key'),
    onTap: () => _toggle(key),
    child: Icon(
      _expanded.contains(key) ? Icons.expand_more : Icons.chevron_right,
      size: 16,
      color: _secondary,
    ),
  );

  Widget _node(_Node n) {
    final s = n.section, o = n.object, object = o != lwNone;
    return InkWell(
      key: Key(object ? 'object-$o' : 'section-$s'),
      onTap: () => _place(
        s,
        extent: object
            ? _doc.extentOf(LwTable.records, _doc.objects.record(o))
            : -1,
      ),
      child: Container(
        color: (object ? o == _object : s == _section)
            ? _accent.withValues(alpha: 0.16)
            : null,
        padding: EdgeInsets.only(
          left: object ? n.depth * _indent : 8,
          right: 8,
        ),
        child: Row(
          children: [
            if (object)
              SizedBox(
                width: 18,
                child: o + 1 < _doc.objects.end(o) ? _chevron(o) : null,
              ),
            Expanded(
              child: Text(
                object ? _map.objectLabel(o) : _map.sectionLabel(s),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: monospace, fontSize: 12),
              ),
            ),
            if (!object) ...[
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
              if (_map.roots(s).isNotEmpty) _chevron(~s),
            ],
          ],
        ),
      ),
    );
  }

  static const _offW = 66.0;
  static const _cellW = 21.0;
  static const _asciiW = 9.0;
  static const _gap = 14.0;
  static const _asciiStart = _offW + _bytesPerRow * _cellW + _gap;
  static const _rowWidth = _asciiStart + _bytesPerRow * _asciiW;

  Widget _hexPane() {
    final body = _map.bodies[_section];
    final lines = (body.end - body.start + _bytesPerRow - 1) ~/ _bytesPerRow;
    final sel = _selected < 0 ? (start: -1, end: -1) : _range();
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
              children: [for (final c in ByteClass.values) _legend(c)],
            ),
          ),
          Expanded(
            child: GestureDetector(
              key: const Key('hex'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _tapHex(d.localPosition, body),
              child: Scrollbar(
                controller: _hexScroll,
                thumbVisibility: true,
                child: ListView.builder(
                  controller: _hexScroll,
                  padding: EdgeInsets.zero,
                  itemCount: lines,
                  itemExtent: _rowHeight,
                  itemBuilder: (context, line) => _hexLine(body, line, sel),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _tapHex(Offset p, ({int start, int end}) body) {
    final line = (p.dy + _hexScroll.offset) ~/ _rowHeight;
    final column = p.dx >= _offW && p.dx < _offW + _bytesPerRow * _cellW
        ? (p.dx - _offW) ~/ _cellW
        : p.dx >= _asciiStart && p.dx < _rowWidth
        ? (p.dx - _asciiStart) ~/ _asciiW
        : -1;
    final at = body.start + line * _bytesPerRow + column;
    column < 0 || at >= body.end ? _place(_section) : _goByte(at);
  }

  static Widget _legend(ByteClass c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 8, height: 8, color: _color(c)),
      const SizedBox(width: 4),
      Text(
        c.label,
        style: const TextStyle(fontSize: 11, color: Color(0xFFBBBBBB)),
      ),
    ],
  );

  Widget _cell(double width, String text, TextStyle style, Color? fill) =>
      Container(
        width: width,
        color: fill,
        alignment: Alignment.center,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.clip,
          style: style,
        ),
      );

  Widget _hexLine(
    ({int start, int end}) body,
    int line,
    ({int start, int end}) sel,
  ) {
    final base = body.start + line * _bytesPerRow;
    final cells = <Widget>[], ascii = <Widget>[];
    for (var at = base; at < base + _bytesPerRow && at < body.end; at++) {
      final byte = _map.image[at];
      final style = _byteStyles[_map.classAt(at, _map.innermost(at)).index];
      final fill = at >= sel.start && at < sel.end
          ? _accent.withValues(alpha: 0.3)
          : null;
      final hex = _cell(
        _cellW,
        byte.toRadixString(16).padLeft(2, '0'),
        style,
        fill,
      );
      cells.add(
        at == _cursor
            ? DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white),
                ),
                child: hex,
              )
            : hex,
      );
      ascii.add(
        _cell(
          _asciiW,
          byte >= 0x20 && byte < 0x7f ? String.fromCharCode(byte) : '·',
          style,
          fill,
        ),
      );
    }
    return Row(
      key: Key('hex-line-$line'),
      children: [
        _cell(
          _offW,
          (base - body.start).toRadixString(16).padLeft(6, '0'),
          _mono.copyWith(color: const Color(0xFF888888)),
          null,
        ),
        ...cells,
        SizedBox(width: _gap + (_bytesPerRow - cells.length) * _cellW),
        ...ascii,
      ],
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

  Widget _detail(BuildContext context) => ListView(
    key: const Key('detail'),
    padding: const EdgeInsets.all(12),
    children: _selected < 0
        ? [..._sectionFacts(context, _section), ..._bodyFacts()]
        : _elementFacts(),
  );

  List<Widget> _elementFacts() {
    final rows = _map.chain(_selected);
    final range = _range();
    final undecoded = _cursor < 0 ? -1 : _map.undecodedAt(_cursor);
    return [
      Text(
        _map.rowLabel(rows.first),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      _kv(
        'bytes',
        '${_bytes(range.end - range.start)} at ${_hex(range.start - _map.bodies[_section].start)}',
      ),
      if (undecoded >= 0)
        _kv('undecoded', _doc.undecodedRanges.why(undecoded).name),
      for (final (i, x) in rows.indexed)
        if (_rowFacts(_doc.extents.table(x)!, _doc.extents.row(x))
            case final facts when facts.isNotEmpty) ...[
          if (i > 0) _heading(_map.rowLabel(x)),
          ...facts,
        ],
      if (_object != lwNone) ..._objectFacts(_object),
    ];
  }

  List<Widget> _bodyFacts() {
    final table = _doc.sections.bodyTable(_section);
    final row = _doc.sections.body(_section);
    final extent = table == LwTable.file ? lwNone : _doc.extentOf(table, row);
    if (extent == lwNone) return const [];
    final facts = _rowFacts(table!, row);
    return facts.isEmpty
        ? const []
        : [_heading(_map.rowLabel(extent)), ...facts];
  }

  List<Widget> _rowFacts(LwTable table, int row) {
    final doc = _doc;
    switch (table) {
      case LwTable.records when _map.objectOpenedBy(row) != lwNone:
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
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('copy-png'),
              onPressed: () => copyPngAndTell(
                context,
                widget.clipboard,
                encodeLegacyIconPng(icon),
                '${icon.tag} icon',
              ),
              icon: const Icon(Icons.content_copy, size: 16),
              label: const Text('Copy as PNG'),
            ),
          ),
        ];
      default:
        return const [];
    }
  }

  List<Widget> _objectFacts(int o) {
    final objects = _doc.objects;
    return [
      _heading('Object'),
      _kv('oid', '${objects.oid(o)}'),
      _kv('class', _doc.className(o)),
      _kv('heap', objects.heap(o).name),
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
      Text(
        'Section ${_map.sectionLabel(s)}',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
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
          child: BlockHexView(document: inner, clipboard: widget.clipboard),
        ),
      ),
    );
  }

  void _copySelection(BuildContext context) {
    final range = _range();
    final hex = [
      for (final byte in Uint8List.sublistView(
        _map.image,
        range.start,
        range.end,
      ))
        byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    Clipboard.setData(ClipboardData(text: hex));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Copied ${_bytes(range.end - range.start)} as hex'),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
