import 'dart:math' as math;

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'heap_view_chrome.dart';
import 'rsrc_facts.dart';

class FrontPanelView extends StatefulWidget {
  FrontPanelView({super.key, required this.document});

  final RsrcDocument? document;

  @override
  State<FrontPanelView> createState() => _FrontPanelViewState();
}

const int _contentMargin = 16;
const double _shelfWidth = 250;
const int _itemCap = 8;
const int _memberCap = 10;

class _FrontPanelViewState extends State<FrontPanelView> {
  final _transform = TransformationController();

  int? _selected;
  Set<int> _members = const {};
  Size? _lastViewport;
  bool _fitted = false;
  bool _shelfOpen = true;

  late final RsrcDocument? _doc = widget.document;

  late final List<int> _panel = _doc == null
      ? const []
      : mainHeapObjects(_doc, LwHeapKind.panel);

  late final (List<int>, Set<int>) _drawn = _doc == null
      ? (const <int>[], const <int>{})
      : panelDrawRows(_doc, _panel);

  late final List<int> _drawable = _drawn.$1;

  late final Rect _content = _doc == null
      ? Rect.zero
      : rowContentRect(_doc.objects, _drawable, margin: _contentMargin);

  late final Map<LwClassRole, int> _counts = countBy(
    _drawable,
    (o) => LwClassRole.of(_doc!.objects.role(o)),
  );

  late final Map<int, int> _controlOf = {
    if (_doc case final doc?)
      for (var c = 0; c < doc.controls.length; c++) ...{
        doc.controls.object(c): c,
        if (doc.controls.display(c) != lwNone) doc.controls.display(c): c,
      },
  };

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_doc == null || _panel.isEmpty) {
      return heapPlaceholder('No front-panel objects recovered in this file.');
    }
    if (_drawable.isEmpty) {
      return heapPlaceholder('Panel has no positioned objects.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heapViewToolbar(
          objectCount: _drawable.length,
          onFit: _fit,
          shelfOpen: _shelfOpen,
          onToggleShelf: () => setState(() => _shelfOpen = !_shelfOpen),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _panelStack()),
              if (_shelfOpen) _shelf(),
            ],
          ),
        ),
      ],
    );
  }

  String _controlTitle(int control) {
    final doc = _doc!;
    final display = doc.controls.display(control);
    final object = display == lwNone ? doc.controls.object(control) : display;
    final label = doc.text(doc.objects.label(object)).trim();
    return label.isNotEmpty ? label : 'control ${doc.objects.oid(object)}';
  }

  Widget _shelf() {
    final doc = _doc!;
    final controls = doc.controls;
    return SizedBox(
      width: _shelfWidth,
      child: ListView(
        padding: const EdgeInsets.only(left: 8),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final entry in _counts.entries)
                LegendChip(
                  color: panelRoleColor(entry.key),
                  label: '${entry.key.name} ${entry.value}',
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (var c = 0; c < controls.length; c++)
            ListTile(
              dense: true,
              leading: Icon(
                controls.indicator(c) != 0 ? Icons.output : Icons.input,
                size: 16,
              ),
              title: Text(_controlTitle(c)),
              subtitle: Text(
                [
                  if (controls.type(c) != lwNone)
                    doc.typeName(controls.type(c)),
                  if (controls.paneTerminal(c) != lwNone)
                    'pane ${controls.paneTerminal(c)}',
                ].join(' · '),
              ),
              onTap: () => _select(
                controls.display(c) != lwNone
                    ? controls.display(c)
                    : controls.object(c),
              ),
            ),
        ],
      ),
    );
  }

  Widget _panelStack() => Stack(
    children: [
      Positioned.fill(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = Size(constraints.maxWidth, constraints.maxHeight);
            if (viewport != _lastViewport) {
              _lastViewport = viewport;
              _fitted = false;
            }
            if (!_fitted) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
            }
            return heapCanvas(
              controller: _transform,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) => _selectAt(details.localPosition),
                child: CustomPaint(
                  size: _content.size,
                  painter: FrontPanelPainter(
                    document: _doc!,
                    drawable: _drawable,
                    labels: _drawn.$2,
                    origin: _content.topLeft,
                    selected: _selected,
                    members: _members,
                  ),
                ),
              ),
            );
          },
        ),
      ),
      if (_selected case final selected?)
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: _FpDetailsCard(
            document: _doc!,
            object: selected,
            control: _controlOf[selected],
            members: _members,
            onClose: () => _select(null),
          ),
        ),
    ],
  );

  void _select(int? object) => setState(() {
    _selected = object;
    _members =
        object != null &&
            _doc!.objects.role(object) == LwClassRole.container.value
        ? _membersOf(object)
        : const {};
  });

  Set<int> _membersOf(int container) {
    final objects = _doc!.objects;
    return {
      for (final o in _drawable)
        if (o > container && o < objects.end(container)) o,
    };
  }

  void _selectAt(Offset local) {
    final objects = _doc!.objects;
    final x = local.dx + _content.left;
    final y = local.dy + _content.top;
    int? hit;
    var bestArea = double.infinity;
    for (final o in _drawable) {
      if (x < objects.left(o) ||
          x > objects.right(o) ||
          y < objects.top(o) ||
          y > objects.bottom(o)) {
        continue;
      }
      final area =
          ((objects.right(o) - objects.left(o)) *
                  (objects.bottom(o) - objects.top(o)))
              .toDouble();
      if (area <= bestArea) {
        bestArea = area;
        hit = o;
      }
    }
    _select(hit);
  }

  void _fit() {
    final viewport = _lastViewport;
    if (viewport == null) return;
    final fit = fitTransform(viewport, _content);
    if (fit == null) return;
    _transform.value = fit.transform;
    _fitted = true;
  }
}

Color panelRoleColor(LwClassRole role) => switch (role) {
  LwClassRole.pane => const Color(0xFFB0BEC5),
  LwClassRole.container => const Color(0xFF9A6B2E),
  LwClassRole.control => const Color(0xFF5C9BD6),
  LwClassRole.part => const Color(0xFFBDBDBD),
  LwClassRole.terminalCluster => const Color(0xFF2BB8A8),
  LwClassRole.unknown ||
  LwClassRole.root ||
  LwClassRole.structure ||
  LwClassRole.frame ||
  LwClassRole.node ||
  LwClassRole.terminal ||
  LwClassRole.wire ||
  LwClassRole.decoration => const Color(0xFF9E9E9E),
};

Color? _rgb(int rgb) => rgb == lwNone ? null : Color(0xFF000000 | rgb);

class FrontPanelPainter extends CustomPainter {
  FrontPanelPainter({
    required this.document,
    required this.drawable,
    required this.labels,
    required this.origin,
    this.selected,
    this.members = const {},
  });

  final RsrcDocument document;
  final List<int> drawable;
  final Set<int> labels;
  final Offset origin;
  final int? selected;
  final Set<int> members;

  static const double _labelFontSize = 12;

  Rect _rectOf(int o) {
    final objects = document.objects;
    return Rect.fromLTRB(
      objects.left(o) - origin.dx,
      objects.top(o) - origin.dy,
      objects.right(o) - origin.dx,
      objects.bottom(o) - origin.dy,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final objects = document.objects;
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final o in drawable) {
      final rect = _rectOf(o);
      if (labels.contains(o)) {
        _paintLabel(canvas, o, rect);
        continue;
      }
      final role = LwClassRole.of(objects.role(o));
      final roleColor = panelRoleColor(role);
      final background = _rgb(objects.background(o));
      final (Color? fillColor, Color strokeColor) = switch (role) {
        LwClassRole.pane => (background ?? const Color(0xFFF5F5F5), roleColor),
        LwClassRole.control => (
          background ?? Colors.white,
          _rgb(objects.chrome(o)) ?? roleColor,
        ),
        LwClassRole.container || LwClassRole.part => (background, roleColor),
        LwClassRole.unknown ||
        LwClassRole.root ||
        LwClassRole.structure ||
        LwClassRole.frame ||
        LwClassRole.node ||
        LwClassRole.terminal ||
        LwClassRole.terminalCluster ||
        LwClassRole.wire ||
        LwClassRole.decoration => (null, roleColor),
      };
      if (fillColor != null) canvas.drawRect(rect, fill..color = fillColor);
      canvas.drawRect(rect, stroke..color = strokeColor);
    }
    final memberPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFFEF6C00);
    for (final member in members) {
      canvas.drawRect(_rectOf(member).inflate(1.5), memberPaint);
    }
    if (selected case final o? when objects.hasBounds(o) != 0) {
      canvas.drawRect(
        _rectOf(o).inflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFFE53935),
      );
    }
  }

  void _paintLabel(Canvas canvas, int o, Rect rect) {
    final objects = document.objects;
    final text = document.text(objects.label(o)).trim();
    if (text.isEmpty) return;
    if (_rgb(objects.background(o)) case final color?) {
      canvas.drawRect(rect, Paint()..color = color);
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: _rgb(objects.foreground(o)) ?? Colors.black,
          fontSize: _labelFontSize,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(rect.width - 2, 1));
    painter.paint(
      canvas,
      Offset(
        rect.left + 1,
        rect.top + math.max(0, (rect.height - painter.height) / 2),
      ),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(FrontPanelPainter old) =>
      !identical(old.document, document) ||
      old.drawable != drawable ||
      old.origin != origin ||
      old.selected != selected ||
      old.members.length != members.length ||
      !old.members.containsAll(members);
}

String? formatControlRange(double minimum, double maximum, int range) {
  final hasMin = range & LwRange.minimum.bits != 0;
  final hasMax = range & LwRange.maximum.bits != 0;
  if (!hasMin && !hasMax) return null;
  String number(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  return '${hasMin ? number(minimum) : '−∞'} … ${hasMax ? number(maximum) : '∞'}';
}

class _FpDetailsCard extends StatelessWidget {
  _FpDetailsCard({
    required this.document,
    required this.object,
    required this.control,
    required this.members,
    required this.onClose,
  });

  final RsrcDocument document;
  final int object;
  final int? control;
  final Set<int> members;
  final VoidCallback onClose;

  String _contentLabel(int o) {
    final label = document.text(document.objects.label(o)).trim();
    return label.isNotEmpty ? label : document.className(o);
  }

  @override
  Widget build(BuildContext context) {
    final doc = document;
    final objects = doc.objects;
    final o = object;
    final cls = doc.className(o);
    final standing = doc.classStanding(o);
    final conf = standing == LwStanding.confirmed ? '' : ' (${standing.name})';
    final role = LwClassRole.of(objects.role(o));
    final label = doc.text(objects.label(o)).trim();
    final type = objects.type(o);
    final c = control;
    final parent = objects.parent(o);
    return HeapDetailsCard(
      swatch: panelRoleColor(role),
      title: label.isNotEmpty ? label : cls,
      subtitle:
          '$cls$conf · ${role.name} · class 0x${objects.classCode(o).toRadixString(16)} · oid ${objects.oid(o)}'
          '${type != lwNone ? ' · ${doc.typeName(type)}' : ''}'
          '${objects.hasBounds(o) != 0 ? ' · ${objects.right(o) - objects.left(o)}×${objects.bottom(o) - objects.top(o)} @(${objects.left(o)},${objects.top(o)})' : ''}'
          '${parent != lwNone ? ' · parent ${objects.oid(parent)}' : ''}',
      details: [
        if (c != null) ...[
          detailLine(
            'data object',
            '${doc.controls.indicator(c) != 0 ? 'indicator' : 'control'}'
                '${doc.controls.paneTerminal(c) == lwNone ? ' · not on the pane' : ' · pane terminal ${doc.controls.paneTerminal(c)}'}',
          ),
          if (doc.controls.itemsCount(c) > 0)
            detailLine(
              'values',
              [
                    for (
                      var t = doc.controls.itemsFirst(c);
                      t <
                          doc.controls.itemsFirst(c) +
                              doc.controls.itemsCount(c);
                      t++
                    )
                      doc.text(doc.derivedTexts.text(t)),
                  ].take(_itemCap).join(', ') +
                  (doc.controls.itemsCount(c) > _itemCap ? ', …' : ''),
            ),
          if (formatControlRange(
                doc.controls.minimum(c),
                doc.controls.maximum(c),
                doc.controls.range(c),
              )
              case final text?)
            detailLine('range', text),
        ],
        if (members.isNotEmpty)
          detailLine(
            'contains',
            members.map(_contentLabel).take(_memberCap).join(', ') +
                (members.length > _memberCap ? ', …' : ''),
          ),
      ],
      onClose: onClose,
    );
  }
}
