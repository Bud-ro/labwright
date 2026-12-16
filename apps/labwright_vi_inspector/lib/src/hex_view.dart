import 'package:flutter/services.dart';
import 'package:labwright_rsrc/description.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'byte_map.dart';
import 'heap_context.dart';
import 'referrers.dart';
import 'row_values.dart';
import 'rsrc_facts.dart';
import 'span_annotations.dart';
import 'vi_icon.dart';

sealed class InspectPlace {
  const InspectPlace();
}

final class RowPlace extends InspectPlace {
  const RowPlace(
    this.table,
    this.row, {
    this.field = lwNoField,
    this.byte = -1,
  });
  final LwTable table;
  final int row;
  final int field;
  final int byte;
  RowPlace withField(int f) => RowPlace(table, row, field: f, byte: byte);
}

final class RunPlace extends InspectPlace {
  const RunPlace(this.table, this.first, this.count);
  final LwTable table;
  final int first;
  final int count;
}

typedef _Step = ({String label, InspectPlace place});

enum SectionOrder {
  file('file order'),
  size('size'),
  undecoded('undecoded bytes'),
  share('undecoded share');

  const SectionOrder(this.label);
  final String label;
}

Color gradeColor(Grade grade) => switch (grade) {
  Grade.decoded => const Color(0xFF81C784),
  Grade.classed => const Color(0xFFE8A33A),
  Grade.undecoded => const Color(0xFFE57373),
  Grade.roleUnknown => const Color(0xFFB39DDB),
  Grade.notObserved => const Color(0xFF64B5F6),
  Grade.notInCatalog => const Color(0xFFFF8A65),
};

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
const Color _link = Color(0xFF64B5F6);
const int _bytesPerRow = 16;
const double _iconPreviewSize = 128;
const int _referrerCap = 200;
const double _rowHeight = 20;
const double _listRowHeight = 26;

class GradeChip extends StatelessWidget {
  const GradeChip(this.grade, {super.key});
  final Grade grade;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(
      color: gradeColor(grade).withValues(alpha: 0.18),
      border: Border.all(color: gradeColor(grade)),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      grade.label,
      style: TextStyle(fontSize: 10.5, color: gradeColor(grade)),
    ),
  );
}

String sizeText(int n) =>
    n >= 1024 ? '${(n / 1024).toStringAsFixed(1)} KB' : '$n B';

String shareText(int part, int total) =>
    total == 0 ? '0%' : '${(100 * part / total).toStringAsFixed(1)}%';

class BlockHexView extends StatefulWidget {
  BlockHexView({
    super.key,
    required this.document,
    this.section = 0,
    this.place,
  });

  final LwDocument document;
  final int section;
  final InspectPlace? place;

  @override
  State<BlockHexView> createState() => _BlockHexViewState();
}

class _BlockHexViewState extends State<BlockHexView> {
  final _hexScroll = ScrollController();
  final _back = <InspectPlace>[];
  final _forward = <InspectPlace>[];
  late DocumentMap _map;
  late Map<int, Grade> _gradeOfExtent;
  late int _section;
  late InspectPlace _place;
  SectionOrder _order = SectionOrder.file;
  bool _showAllReferrers = false;
  bool _tableDocOpen = false;
  String _filter = '';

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
    _gradeOfExtent = {for (final r in _map.ranges) r.extent: r.grade};
    _section = widget.section;
    _place = widget.place ?? _headPlace(widget.section);
    _sectionOf(_place);
  }

  InspectPlace _headPlace(int section) {
    final table = _doc.sections.bodyTable(section);
    if (table == null || table == LwTable.file) {
      return RowPlace(LwTable.sections, section);
    }
    return RowPlace(table, _doc.sections.body(section));
  }

  @override
  void dispose() {
    _hexScroll.dispose();
    super.dispose();
  }

  int _extentOfPlace(InspectPlace place) => switch (place) {
    RowPlace(:final table, :final row, :final field, :final byte) =>
      byte >= 0
          ? _map.innermost(byte)
          : switch (_map.extentOf(table, row, field)) {
              -1 when field != lwNoField => _map.extentOf(table, row),
              final e => e,
            },
    RunPlace() => -1,
  };

  void _sectionOf(InspectPlace place) {
    final at = switch (place) {
      RowPlace(:final byte) when byte >= 0 => byte,
      _ => switch (_extentOfPlace(place)) {
        -1 => -1,
        final e => _map.starts[e],
      },
    };
    if (at < 0) return;
    final s = _map.sectionAt(at);
    if (s >= 0) _section = s;
  }

  void go(InspectPlace place) {
    setState(() {
      _back.add(_place);
      _forward.clear();
      _show(place);
    });
  }

  void _show(InspectPlace place) {
    _place = place;
    _showAllReferrers = false;
    _filter = '';
    final before = _section;
    _sectionOf(place);
    final e = _extentOfPlace(place);
    final at = switch (place) {
      RowPlace(:final byte) when byte >= 0 => byte,
      _ => e < 0 ? -1 : _map.starts[e],
    };
    if (at < 0) return;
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
  static final _row = RegExp(r'^([a-z_]+)\s*#(\d+)$');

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

  InspectPlace? _find(String q) {
    final doc = _doc;
    if (_oid.firstMatch(q) case final m?) {
      final o = doc.objects.find(int.parse(m[1]!));
      return o == lwNone ? null : RowPlace(LwTable.objects, o);
    }
    if (_offset.hasMatch(q)) {
      final body = _map.bodies[_section];
      final at =
          body.start +
          (q.startsWith('0x')
              ? int.parse(q.substring(2), radix: 16)
              : int.parse(q));
      final e = at < body.end ? _map.innermost(at) : -1;
      return e < 0 ? null : _placeOfExtent(e, at);
    }
    if (_row.firstMatch(q) case final m?) {
      final row = int.parse(m[2]!);
      for (final t in lwDescription.tables) {
        if (t.tableName == m[1] &&
            t.layerName != 'catalog' &&
            row < doc.rowsOf(t.table).length) {
          return RowPlace(t.table, row);
        }
      }
      return null;
    }
    for (var s = 0; s < doc.sections.length; s++) {
      if (doc.sectionTag(s) == q) return _headPlace(s);
    }
    final e = _map.findText(q, _cursor());
    return e < 0 ? null : _placeOfExtent(e, _map.starts[e]);
  }

  RowPlace _placeOfExtent(int e, int at) {
    final extents = _doc.extents;
    return RowPlace(
      extents.table(e)!,
      extents.row(e),
      field: extents.fieldIndex(e),
      byte: at,
    );
  }

  int _cursor() => switch (_place) {
    RowPlace(:final byte) when byte >= 0 => byte,
    _ => switch (_extentOfPlace(_place)) {
      -1 => _map.bodies[_section].start - 1,
      final e => _map.starts[e],
    },
  };

  void _goBack() => setState(() {
    _forward.add(_place);
    _show(_back.removeLast());
  });

  void _goForward() => setState(() {
    _back.add(_place);
    _show(_forward.removeLast());
  });

  void _nextRange(Grade grade) {
    final i = _map.nextRange(_cursor(), grade);
    if (i < 0) return;
    final r = _map.ranges[i];
    go(_placeOfExtent(r.extent, r.start));
  }

  ({int start, int end}) _selection() {
    final e = _extentOfPlace(_place);
    if (e < 0) return (start: -1, end: -1);
    if (_place case RowPlace(
      :final byte,
      :final field,
    ) when byte >= 0 && field == lwNoField) {
      final extents = _doc.extents;
      final row = _map.extentOf(extents.table(e)!, extents.row(e));
      if (row >= 0) return (start: _map.starts[row], end: _map.ends[row]);
    }
    return (start: _map.starts[e], end: _map.ends[e]);
  }

  @override
  Widget build(BuildContext context) {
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
              SizedBox(width: 250, child: _sectionList()),
              const VerticalDivider(width: 1),
              _hexPane(),
              const VerticalDivider(width: 1),
              Expanded(
                child: switch (_place) {
                  final RowPlace p => _rowDetail(context, p),
                  final RunPlace p => _runList(p),
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _topBar(BuildContext context) {
    final undecoded = _map.tallies.fold(0, (s, t) => s + t.undecoded);
    final bytes = _map.tallies.fold(0, (s, t) => s + t.bytes);
    final classed = _map.tallies.fold(0, (s, t) => s + t.classed);
    final section = _section;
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
          child: Text(
            'File: ${sizeText(bytes)} of section bodies · '
            '${sizeText(undecoded)} undecoded (${shareText(undecoded, bytes)}) · '
            '${sizeText(classed)} classed · ${_doc.faults.length} faults',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ),
        for (final g in [Grade.undecoded, Grade.classed, Grade.roleUnknown])
          TextButton.icon(
            key: Key('next-${g.name}'),
            onPressed: _map.ranges.any((r) => r.grade == g)
                ? () => _nextRange(g)
                : null,
            icon: Icon(Icons.skip_next, size: 16, color: gradeColor(g)),
            label: Text(
              'Next ${g.label}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        SizedBox(
          width: 220,
          child: TextField(
            key: const Key('go-to'),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'go to: oid 12, 0x1f0, node #3, BDHb, text',
            ),
            style: const TextStyle(fontSize: 12),
            onSubmitted: (q) => _goTo(context, q.trim()),
          ),
        ),
        _copyMenu(context, section),
      ],
    );
  }

  List<_Step> _steps() {
    final doc = _doc;
    final place = _place;
    if (place is RunPlace) {
      return [
        (
          label:
              '${tableName(place.table)} #${place.first} … #${place.first + place.count - 1}',
          place: place,
        ),
      ];
    }
    final p = place as RowPlace;
    final e = _extentOfPlace(p);
    final steps = <_Step>[];
    if (e < 0) {
      steps.add((
        label: titleOf(doc, p.table, p.row),
        place: RowPlace(p.table, p.row),
      ));
    } else {
      final extents = doc.extents;
      for (final x in _map.chain(e)) {
        final table = extents.table(x)!;
        final row = extents.row(x);
        final field = extents.fieldIndex(x);
        if (field != lwNoField) {
          steps.add((
            label: lwDescribeTable(table).fields[field].name,
            place: RowPlace(table, row, field: field),
          ));
          continue;
        }
        if (table == LwTable.records) {
          for (final r in heapContext(_map, row).records) {
            steps.add((
              label: titleOf(doc, table, r),
              place: RowPlace(table, r),
            ));
          }
          continue;
        }
        steps.add((
          label: switch (table) {
            LwTable.file => 'file \'${doc.fileKind()}\'',
            LwTable.sections => _sectionStep(row),
            _ => titleOf(doc, table, row),
          },
          place: RowPlace(table, row),
        ));
      }
    }
    if (p.field != lwNoField &&
        (steps.isEmpty ||
            steps.last.label !=
                lwDescribeTable(p.table).fields[p.field].name)) {
      steps.add((
        label: lwDescribeTable(p.table).fields[p.field].name,
        place: p,
      ));
    }
    return steps;
  }

  String _sectionStep(int section) {
    final doc = tagDoc(_doc.sections.tag(section));
    return 'section ${_map.sectionLabel(section)}${doc == null ? '' : ' · ${docSummary(doc)}'}';
  }

  Widget _breadcrumb() {
    final steps = _steps();
    final at = switch (_place) {
      RowPlace(:final byte) when byte >= 0 => byte,
      _ => -1,
    };
    return Wrap(
      key: const Key('breadcrumb'),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, s) in steps.indexed) ...[
          if (i > 0)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 3),
              child: Icon(Icons.chevron_right, size: 14, color: Colors.grey),
            ),
          InkWell(
            onTap: () => go(s.place),
            child: Text(
              s.label,
              style: TextStyle(
                fontSize: 12,
                color: i == steps.length - 1 ? null : _link,
                fontWeight: i == steps.length - 1 ? FontWeight.bold : null,
              ),
            ),
          ),
        ],
        if (at >= 0)
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(
              'byte 0x${at.toRadixString(16)} of the inflated file'
              '${_bodyOffset(at)}${_stored(at)}',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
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
              const Text('Sections by ', style: TextStyle(fontSize: 12)),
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
    return InkWell(
      key: Key('section-$s'),
      onTap: () => go(_headPlace(s)),
      child: Container(
        color: selected ? const Color(0x2264B5F6) : null,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                Text(
                  sizeText(t.bytes),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
            if (doc != null)
              Text(
                docSummary(doc),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: Colors.grey),
              ),
            if (t.undecoded > 0 || opaque || t.faults > 0)
              Text(
                [
                  if (opaque) 'opaque',
                  if (t.undecoded > 0)
                    'undecoded ${sizeText(t.undecoded)} · ${shareText(t.undecoded, t.bytes)}'
                        '${_doc.sections.bodyTable(s) == LwTable.file ? ' in the file inside' : ''}',
                  if (t.faults > 0)
                    '${t.faults} fault${t.faults == 1 ? '' : 's'}',
                ].join(' · '),
                style: TextStyle(
                  fontSize: 10.5,
                  color: gradeColor(Grade.undecoded),
                ),
              ),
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
    final cursor = switch (_place) {
      RowPlace(:final byte) => byte,
      _ => -1,
    };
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
                for (final g in [
                  Grade.undecoded,
                  Grade.classed,
                  Grade.roleUnknown,
                ])
                  _legend(gradeColor(g), g.label),
                _legend(_tablePalette.first, 'decoded rows, shaded by row'),
                _legend(_outside, 'framing only'),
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
                    _hexLine(body.start, body.end, line, sel, cursor),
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
      Container(width: 9, height: 9, color: color),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(fontSize: 10.5, color: color)),
    ],
  );

  Color _byteColor(int e) {
    if (e < 0) return _outside;
    final grade = _gradeOfExtent[e];
    if (grade != null) return gradeColor(grade);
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
    if (e >= 0) go(_placeOfExtent(e, at));
  }

  Widget _linkText(String text, VoidCallback onTap, {Key? key}) => InkWell(
    key: key,
    onTap: onTap,
    child: Text(
      text,
      style: const TextStyle(
        color: _link,
        decoration: TextDecoration.underline,
        decorationColor: _link,
        fontSize: 12.5,
      ),
    ),
  );

  Widget _rowDetail(BuildContext context, RowPlace p) {
    final doc = _doc;
    final rows = doc.rowsOf(p.table);
    if (p.row >= rows.length) {
      return Center(child: Text('${tableName(p.table)} has no row ${p.row}'));
    }
    final info = lwDescribeTable(p.table);
    final views = rowView(doc, p.table, p.row);
    final e = _map.extentOf(p.table, p.row);
    final icon = p.table == LwTable.icons ? iconAt(doc, p.row) : null;
    final selectedField = p.field == lwNoField || p.field >= views.length
        ? null
        : views[p.field];
    return ListView(
      key: const Key('detail'),
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                titleOf(doc, p.table, p.row),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            _linkText(
              'all ${rows.length} rows',
              () => go(RunPlace(p.table, 0, rows.length)),
              key: const Key('all-rows'),
            ),
          ],
        ),
        Text(
          [
            '${info.name} · ${info.layerName} table',
            if (e >= 0)
              'bytes 0x${_map.starts[e].toRadixString(16)} … 0x${_map.ends[e].toRadixString(16)} · ${byteCount(_map.ends[e] - _map.starts[e])}'
            else if (info.layerName == 'derived')
              'derived: no bytes of its own',
          ].join(' · '),
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
        if (info.doc.isNotEmpty) ...[
          const SizedBox(height: 6),
          InkWell(
            onTap: () => setState(() => _tableDocOpen = !_tableDocOpen),
            child: Text(
              _tableDocOpen ? info.doc : docSummary(info.doc),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
        ],
        if (icon != null) ...[
          const SizedBox(height: 8),
          CustomPaint(
            size: const Size.square(_iconPreviewSize),
            painter: LegacyIconPainter(icon),
          ),
        ],
        ..._heapContext(p),
        ..._sectionExtras(context, p, views),
        const SizedBox(height: 10),
        for (final v in views) _fieldTile(p, v, v == selectedField),
        if (selectedField != null) _fieldDetail(p, selectedField),
        const SizedBox(height: 10),
        _referrers(p),
      ],
    );
  }

  List<Widget> _heapContext(RowPlace p) {
    final doc = _doc;
    final int record;
    if (p.table == LwTable.records) {
      record = p.row;
    } else if (p.table == LwTable.objects) {
      record = doc.objects.record(p.row);
    } else {
      return const [];
    }
    final ctx = heapContext(_map, record);
    final attribute = recordCatalogRow(doc, record);
    final why = _map.undecodedWhy(LwTable.records, record);
    return [
      const SizedBox(height: 8),
      Container(
        key: const Key('heap-context'),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x33FFFFFF)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'In the object tree',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            if (ctx.objects.isEmpty)
              const Text(
                'no object encloses this record',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              )
            else
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (i, o) in ctx.objects.indexed) ...[
                    if (i > 0)
                      const Icon(
                        Icons.chevron_right,
                        size: 14,
                        color: Colors.grey,
                      ),
                    _linkText(
                      objectName(doc, o),
                      () => go(RowPlace(LwTable.objects, o)),
                    ),
                  ],
                ],
              ),
            if (p.table == LwTable.records) ...[
              const SizedBox(height: 4),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'record path: ',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  for (final (i, r) in ctx.records.indexed) ...[
                    if (i > 0)
                      const Icon(
                        Icons.chevron_right,
                        size: 14,
                        color: Colors.grey,
                      ),
                    r == record
                        ? Text(
                            recordName(doc, r),
                            style: const TextStyle(fontSize: 12.5),
                          )
                        : _linkText(
                            recordName(doc, r),
                            () => go(RowPlace(LwTable.records, r)),
                          ),
                  ],
                ],
              ),
              if (attribute != null)
                Text(
                  '${attribute['name']}: ${catalogNote(LwTable.attributes, attribute)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                )
              else if (doc.records.shape(record) != LwRecordShape.object)
                const Row(
                  children: [
                    Text('id ', style: TextStyle(fontSize: 12)),
                    GradeChip(Grade.notInCatalog),
                  ],
                ),
              if (why != null)
                Row(
                  children: [
                    const Text(
                      'its bytes count as',
                      style: TextStyle(fontSize: 12),
                    ),
                    const GradeChip(Grade.undecoded),
                    Text(' ${why.name}', style: const TextStyle(fontSize: 12)),
                  ],
                ),
              if (_map.objectOfRecord[record] case final o?)
                _linkText(
                  'object row #$o',
                  () => go(RowPlace(LwTable.objects, o)),
                ),
            ] else
              _linkText(
                'its record #$record',
                () => go(RowPlace(LwTable.records, record)),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _sectionExtras(
    BuildContext context,
    RowPlace p,
    List<FieldView> views,
  ) {
    final doc = _doc;
    final int section;
    if (p.table == LwTable.sections) {
      section = p.row;
    } else if (doc.sections.bodyTable(_section) == p.table &&
        doc.sections.body(_section) == p.row) {
      section = _section;
    } else {
      return const [];
    }
    final faults = [
      for (var f = 0; f < doc.faults.length; f++)
        if (doc.faults.section(f) == section) f,
    ];
    final reasons = lwDescribeTable(
      LwTable.faults,
    ).fields.firstWhere((f) => f.name == 'reason');
    return [
      if (doc.sections.bodyTable(section) == LwTable.opaques)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Row(
            children: [
              Text(
                'The reader does not read this section:',
                style: TextStyle(fontSize: 12),
              ),
              GradeChip(Grade.undecoded),
            ],
          ),
        ),
      for (final f in faults)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Fault: ${fieldView(doc, doc.faults, f, lwDescribeTable(LwTable.faults).fields.indexOf(reasons)).text}',
                    style: TextStyle(
                      fontSize: 12,
                      color: gradeColor(Grade.undecoded),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _linkText(
                    'at body byte 0x${doc.faults.at(f).toRadixString(16)}',
                    () {
                      final at = _map.bodies[section].start + doc.faults.at(f);
                      final e = _map.innermost(at);
                      go(
                        e < 0
                            ? RowPlace(LwTable.faults, f)
                            : RowPlace(
                                doc.extents.table(e)!,
                                doc.extents.row(e),
                                field: doc.extents.fieldIndex(e),
                                byte: at,
                              ),
                      );
                    },
                  ),
                ],
              ),
              if (fieldView(
                    doc,
                    doc.faults,
                    f,
                    lwDescribeTable(LwTable.faults).fields.indexOf(reasons),
                  ).note
                  case final note?)
                Text(
                  note,
                  style: const TextStyle(fontSize: 11.5, color: Colors.grey),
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
    final inner = _doc.open(section);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: BlockHexView(document: inner),
        ),
      ),
    ).whenComplete(inner.dispose);
  }

  Widget _fieldTile(RowPlace p, FieldView v, bool selected) {
    final f = v.field;
    final valueStyle = const TextStyle(fontSize: 12.5, fontFamily: 'monospace');
    final Widget value;
    if (v.links) {
      value = _linkText(
        v.text,
        () => go(
          v.count == 1
              ? RowPlace(v.table!, v.first)
              : RunPlace(v.table!, v.first, v.count),
        ),
        key: Key('link-${f.name}'),
      );
    } else if (v.span case final span? when _spanTarget(span) != null) {
      value = _linkText(
        v.text,
        () => go(_spanTarget(span)!),
        key: Key('link-${f.name}'),
      );
    } else {
      value = Text(v.text, style: valueStyle);
    }
    return InkWell(
      key: Key('field-${f.name}'),
      onTap: () => go(p.withField(v.index)),
      child: Container(
        color: selected ? const Color(0x2264B5F6) : null,
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 150,
                  child: Text(
                    f.name,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.grey,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
                Expanded(child: value),
                if (v.grade != Grade.decoded) GradeChip(v.grade),
              ],
            ),
            if (v.chosen case final c?)
              Padding(
                padding: const EdgeInsets.only(left: 150),
                child: Text(
                  'case ${c.when ?? c.value}, chosen by ${f.selector} = ${v.selectorValue}',
                  style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                ),
              ),
            if (v.note case final note? when !selected)
              Padding(
                padding: const EdgeInsets.only(left: 150),
                child: Text(
                  docSummary(note),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                ),
              ),
            if (f.doc.isNotEmpty && !selected)
              Padding(
                padding: const EdgeInsets.only(left: 150),
                child: Text(
                  docSummary(f.doc),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Color(0xFF9E9E9E),
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  InspectPlace? _spanTarget(LwSpan span) {
    final e = _map.extentOfSpan(span);
    if (e < 0) return null;
    final extents = _doc.extents;
    return RowPlace(
      extents.table(e)!,
      extents.row(e),
      field: extents.fieldIndex(e),
      byte: _map.starts[e],
    );
  }

  Widget _fieldDetail(RowPlace p, FieldView v) {
    final f = v.field;
    final e = _map.extentOf(p.table, p.row, v.index);
    return Container(
      key: const Key('field-detail'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0x33FFFFFF)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                f.name,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
              GradeChip(v.grade),
            ],
          ),
          if (f.doc.isNotEmpty) ...[
            const SizedBox(height: 4),
            SelectableText(f.doc, style: const TextStyle(fontSize: 12)),
          ],
          if (v.note case final note?) ...[
            const SizedBox(height: 4),
            SelectableText(
              note,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            [
              'in the row: offset ${f.offset}, ${byteCount(f.size)}, raw 0x${v.raw.toRadixString(16)}',
              if (e >= 0)
                'in the file: 0x${_map.starts[e].toRadixString(16)}, ${byteCount(_map.ends[e] - _map.starts[e])}'
              else
                'no extent of its own',
              if (f.isKey) 'key part ${f.keyPart}',
            ].join(' · '),
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          if (f.cases.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Cases, by ${f.selector}:',
              style: const TextStyle(fontSize: 12),
            ),
            for (final c in f.cases)
              Text(
                '${identical(c, v.chosen) ? '▶' : '  '} ${c.when ?? '0x${c.value.toRadixString(16)}'}: '
                '${c.type.name}${c.refers == null ? '' : ' of ${tableName(c.refers!)}'}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  color: identical(c, v.chosen) ? null : Colors.grey,
                ),
              ),
            if (f.otherwise case final o?)
              Text(
                '   otherwise: $o',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  color: Colors.grey,
                ),
              ),
          ],
          if (v.span case final span?) ...[
            const SizedBox(height: 4),
            StringPreview(
              hexPreview(
                _doc.bytes(span).length > 256
                    ? _doc.bytes(span).sublist(0, 256)
                    : _doc.bytes(span),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _referrers(RowPlace p) => FutureBuilder<ReferrerIndex>(
    key: ValueKey('referrers-${p.table.index}-${p.row}'),
    future: referrersOf(_doc, p.table),
    builder: (context, snapshot) {
      final index = snapshot.data;
      if (index == null) {
        return Text(
          snapshot.hasError
              ? 'What points here: ${snapshot.error}'
              : 'What points here: finding…',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        );
      }
      final refs = index.of(p.row);
      final shown = _showAllReferrers ? refs : refs.take(_referrerCap).toList();
      return Column(
        key: const Key('referrers'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            refs.isEmpty
                ? 'Nothing points here'
                : 'What points here (${refs.length})',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          for (final r in shown)
            Row(
              children: [
                Flexible(
                  child: _linkText(
                    titleOf(_doc, r.table, r.row),
                    () => go(RowPlace(r.table, r.row, field: r.field)),
                  ),
                ),
                Text(
                  '  .${lwDescribeTable(r.table).fields[r.field].name}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.grey,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          if (shown.length < refs.length)
            TextButton(
              onPressed: () => setState(() => _showAllReferrers = true),
              child: Text('show all ${refs.length}'),
            ),
        ],
      );
    },
  );

  Widget _runList(RunPlace p) {
    final doc = _doc;
    final rows = [
      for (var r = p.first; r < p.first + p.count; r++)
        if (_filter.isEmpty ||
            titleOf(doc, p.table, r).toLowerCase().contains(_filter))
          r,
    ];
    final info = lwDescribeTable(p.table);
    return Column(
      key: const Key('run'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${info.tableName}: rows #${p.first} … #${p.first + p.count - 1}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (info.doc.isNotEmpty)
                Text(
                  docSummary(info.doc),
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              TextField(
                key: const Key('run-filter'),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'filter rows by their title',
                ),
                style: const TextStyle(fontSize: 12.5),
                onSubmitted: (t) => setState(() => _filter = t.toLowerCase()),
              ),
              Text(
                _filter.isEmpty
                    ? '${rows.length} rows'
                    : '${rows.length} rows match "$_filter"',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemExtent: _listRowHeight,
            itemBuilder: (context, i) => InkWell(
              onTap: () => go(RowPlace(p.table, rows[i])),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  titleOf(doc, p.table, rows[i]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ),
          ),
        ),
      ],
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
