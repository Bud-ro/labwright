import 'dart:math' as math;

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:material_ui/material_ui.dart';

import 'diagram_scene.dart';
import 'heap_view_chrome.dart';

class FrontPanelView extends StatefulWidget {
  FrontPanelView({super.key, required this.document});

  final LwDocument? document;

  @override
  State<FrontPanelView> createState() => _FrontPanelViewState();
}

const int _contentMargin = 16;
const double _shelfWidth = 250;
const int _itemCap = 8;
const int _memberCap = 10;

enum PanelRole {
  pane(Color(0xFFB0BEC5)),
  container(Color(0xFF9A6B2E)),
  control(Color(0xFF5C9BD6)),
  part(Color(0xFFBDBDBD)),
  terminalCluster(Color(0xFF2BB8A8)),
  root(Color(0xFF9E9E9E)),
  unknown(Color(0xFF9E9E9E));

  const PanelRole(this.color);

  final Color color;

  static PanelRole of(LwObject o) {
    final c = o.class$;
    if (o.kind == LwObjectKind.pane || c == LwObjectClass.splitter) return pane;
    if (c == LwObjectClass.array ||
        c == LwObjectClass.cluster ||
        c == LwObjectClass.controlGroup ||
        c == LwObjectClass.radioButtons ||
        c == LwObjectClass.tabControl ||
        c == LwObjectClass.tabPage ||
        c == LwObjectClass.tabPages ||
        c == LwObjectClass.typeDefinition) {
      return container;
    }
    if (c == LwObjectClass.terminalCluster) return terminalCluster;
    if (c == LwObjectClass.graphLegend) return part;
    if (o.kind == LwObjectKind.control || o.kind == LwObjectKind.dco)
      return control;
    if (o.kind == LwObjectKind.part ||
        o.kind == LwObjectKind.label ||
        o.kind == LwObjectKind.tipStrip ||
        c == LwObjectClass.connectorTerminal ||
        c == LwObjectClass.listItem ||
        c == LwObjectClass.mixedSignalPlotArea ||
        c == LwObjectClass.scale) {
      return part;
    }
    if (c == LwObjectClass.panelProperties ||
        c == LwObjectClass.panelRecord0101 ||
        c == LwObjectClass.panelRoot ||
        c == LwObjectClass.root) {
      return root;
    }
    return unknown;
  }
}

Rect _rect(LwRect r) => Rect.fromLTRB(
  r.left.toDouble(),
  r.top.toDouble(),
  r.right.toDouble(),
  r.bottom.toDouble(),
);

Rect _contentOf(List<LwPaint> rows) {
  Rect? box;
  for (final p in rows) {
    final r = _rect(p.rect);
    box = box == null ? r : box.expandToInclude(r);
  }
  return box == null ? Rect.zero : box.inflate(_contentMargin.toDouble());
}

String _titleOf(LwObject o) {
  final label = o.control?.label;
  final text = label == null ? '' : sceneObjectText(label).trim();
  return text.isNotEmpty ? text : 'control ${o.oid}';
}

String? _typeNameOf(LwType? t) {
  if (t == null) return null;
  final label = t.label.trim();
  return label.isNotEmpty ? label : t.code.name;
}

class _FrontPanelViewState extends State<FrontPanelView> {
  final _transform = TransformationController();

  LwObject? _selected;
  Set<LwObject> _members = const {};
  Size? _lastViewport;
  bool _fitted = false;
  bool _shelfOpen = true;

  late final LwPanel? _panel = widget.document?.doc.vi?.frontPanel;

  late final List<LwPaint> _drawable = _panel?.paint ?? const [];

  late final Rect _content = _contentOf(_drawable);

  late final Map<PanelRole, int> _counts = countBy(
    _drawable,
    (p) => PanelRole.of(p.object),
  );

  late final List<LwObject> _dcos = [
    if (_panel?.root case final root?) ..._dcosUnder(root),
  ];

  static Iterable<LwObject> _dcosUnder(LwObject o) sync* {
    if (o.dco != null) yield o;
    for (final c in o.children) {
      yield* _dcosUnder(c);
    }
  }

  late final Map<LwObject, LwObject> _dcoOf = {
    for (final d in _dcos) ...{d: d, if (d.dco!.ddoRef case final c?) c: d},
  };

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_panel == null) {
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

  Widget _shelf() => SizedBox(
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
                color: entry.key.color,
                label: '${entry.key.name} ${entry.value}',
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (final d in _dcos)
          ListTile(
            dense: true,
            leading: Icon(
              (d.dco!.ddoRef ?? d).objFlags.indicator
                  ? Icons.output
                  : Icons.input,
              size: 16,
            ),
            title: Text(_titleOf(d.dco!.ddoRef ?? d)),
            subtitle: Text(
              [
                ?_typeNameOf(d.typeDescIndex),
                if (d.dco!.conNum >= 0) 'pane ${d.dco!.conNum}',
              ].join(' · '),
            ),
            onTap: () => _select(d.dco!.ddoRef ?? d),
          ),
      ],
    ),
  );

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
                    rows: _drawable,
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
            object: selected,
            dco: _dcoOf[selected],
            members: _members,
            onClose: () => _select(null),
          ),
        ),
    ],
  );

  void _select(LwObject? object) => setState(() {
    _selected = object;
    _members = object != null && PanelRole.of(object) == PanelRole.container
        ? {
            for (final p in _drawable)
              if (_holds(object, p.object)) p.object,
          }
        : const {};
  });

  static bool _holds(LwObject outer, LwObject inner) {
    for (var at = inner.owner; at != null; at = at.owner) {
      if (at == outer) return true;
    }
    return false;
  }

  void _selectAt(Offset local) {
    final x = local.dx + _content.left;
    final y = local.dy + _content.top;
    LwObject? hit;
    var bestArea = double.infinity;
    for (final p in _drawable) {
      final r = _rect(p.rect);
      if (x < r.left || x > r.right || y < r.top || y > r.bottom) continue;
      final area = r.width * r.height;
      if (area <= bestArea) {
        bestArea = area;
        hit = p.object;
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

class FrontPanelPainter extends CustomPainter {
  FrontPanelPainter({
    required this.rows,
    required this.origin,
    this.selected,
    this.members = const {},
  });

  final List<LwPaint> rows;
  final Offset origin;
  final LwObject? selected;
  final Set<LwObject> members;

  static const double _labelFontSize = 12;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final p in rows) {
      final o = p.object;
      final rect = _rect(p.rect).shift(-origin);
      if (p.flags.label) {
        _paintLabel(canvas, o, rect);
        continue;
      }
      final role = PanelRole.of(o);
      final background = _color(sceneBackground(o));
      final (Color? fillColor, Color strokeColor) = switch (role) {
        PanelRole.pane => (background ?? const Color(0xFFF5F5F5), role.color),
        PanelRole.control => (
          background ?? Colors.white,
          _color(sceneBorder(o)) ?? role.color,
        ),
        PanelRole.container || PanelRole.part => (background, role.color),
        PanelRole.terminalCluster ||
        PanelRole.root ||
        PanelRole.unknown => (null, role.color),
      };
      if (fillColor != null) canvas.drawRect(rect, fill..color = fillColor);
      canvas.drawRect(rect, stroke..color = strokeColor);
    }
    final memberPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFFEF6C00);
    for (final member in members) {
      canvas.drawRect(
        _rect(member.area).shift(-origin).inflate(1.5),
        memberPaint,
      );
    }
    if (selected case final o?) {
      canvas.drawRect(
        _rect(o.area).shift(-origin).inflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFFE53935),
      );
    }
  }

  static Color? _color(int? rgb) =>
      rgb == null ? null : Color(0xFF000000 | rgb);

  void _paintLabel(Canvas canvas, LwObject o, Rect rect) {
    final text = sceneObjectText(o).trim();
    if (text.isEmpty) return;
    if (_color(sceneBackground(o)) case final color?) {
      canvas.drawRect(rect, Paint()..color = color);
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: _color(sceneForeground(o)) ?? Colors.black,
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
      !identical(old.rows, rows) ||
      old.origin != origin ||
      old.selected != selected ||
      old.members.length != members.length ||
      !old.members.containsAll(members);
}

String? formatControlRange(LwData minimum, LwData maximum) {
  num? number(LwData v) => v.double$ ?? v.single ?? v.integer;
  final lo = number(minimum), hi = number(maximum);
  if (lo == null && hi == null) return null;
  String text(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  return '${lo == null ? '−∞' : text(lo)} … ${hi == null ? '∞' : text(hi)}';
}

class _FpDetailsCard extends StatelessWidget {
  _FpDetailsCard({
    required this.object,
    required this.dco,
    required this.members,
    required this.onClose,
  });

  final LwObject object;
  final LwObject? dco;
  final Set<LwObject> members;
  final VoidCallback onClose;

  static String _className(LwObject o) =>
      o.class$.name ?? 'class 0x${o.class$.value.toRadixString(16)}';

  static String _contentLabel(LwObject o) {
    final label = sceneObjectText(o).trim();
    return label.isNotEmpty ? label : _className(o);
  }

  @override
  Widget build(BuildContext context) {
    final o = object;
    final cls = _className(o);
    final role = PanelRole.of(o);
    final label =
        (o.control?.label == null
                ? sceneObjectText(o)
                : sceneObjectText(o.control!.label!))
            .trim();
    final type = _typeNameOf(o.typeDescIndex);
    final b = o.bounds;
    final a = o.area;
    final owner = o.owner;
    final items = [
      for (final p in o.control?.parts ?? const <LwObject>[])
        if (p.class$ == LwObjectClass.itemList) ...p.part!.bufValue,
    ];
    final control = o.control;
    return HeapDetailsCard(
      swatch: role.color,
      title: label.isNotEmpty ? label : cls,
      subtitle:
          '$cls · ${role.name} · class 0x${o.class$.value.toRadixString(16)} · oid ${o.oid}'
          '${type != null ? ' · $type' : ''}'
          '${b.left != 0 || b.top != 0 || b.right != 0 || b.bottom != 0 ? ' · ${a.right - a.left}×${a.bottom - a.top} @(${a.left},${a.top})' : ''}'
          '${owner != null ? ' · parent ${owner.oid}' : ''}',
      details: [
        if (dco case final d?)
          detailLine(
            'data object',
            '${o.objFlags.indicator ? 'indicator' : 'control'}'
                '${d.dco!.conNum < 0 ? ' · not on the pane' : ' · pane terminal ${d.dco!.conNum}'}',
          ),
        if (items.isNotEmpty)
          detailLine(
            'values',
            items.take(_itemCap).join(', ') +
                (items.length > _itemCap ? ', …' : ''),
          ),
        if (control != null)
          if (formatControlRange(control.stdNumMin, control.stdNumMax)
              case final text?)
            detailLine('range', text),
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
