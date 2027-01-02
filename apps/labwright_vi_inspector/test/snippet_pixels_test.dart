@Tags(['corpus'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:labwright_vi_inspector/src/bd_color_aliases.dart';
import 'package:labwright_vi_inspector/src/bd_oracle.dart'
    show BdRaster, BdRegistration, derivePictureStyle, imageToPng;
import 'package:labwright_vi_inspector/src/bd_text_font.dart';
import 'package:labwright_vi_inspector/src/diagram_scene.dart';
import 'package:labwright_vi_inspector/src/diagram_view.dart';
import 'package:labwright_vi_inspector/src/subvi_icon_resolver.dart';
import 'package:labwright_vi_inspector/src/vi_icon.dart';

import 'util.dart';

enum _Scored { right, wrong, masked }

enum TextLook { bilevel, clearType, grayscale, blended, none }

/// How the ink of a label's text in our drawing compares with the picture's: the bounding boxes of the pixels other
/// than the most common color of the label's rect agree within [_layoutSlack] pixels on every edge, or differ first
/// in width, in height, in where they lie, or one of them holds no ink.
enum TextLayout { agrees, width, height, origin, missing, extra }

const int _black = 0x000000;
const int _white = 0xffffff;
const int _gridGray = 0xe2e2e2;
const int _gridDarkest = 0xb0;
const int _gridLeast = 4;
const int _fringeLead = 0x30;
const int _grayscaleLevels = 64;
const int _blendedPercent = 20;
const int _wireReach = 2;
const String _noRow = 'no row';
const int _layoutSlack = 2;
const int _goalPercent = 95;
const int _wrongListed = 100;
const bool _systemFonts = bool.fromEnvironment('PIXEL_SYSTEM_FONTS');
final String _textRow = LwPaintPart.text.name;

final class Measured {
  Measured(this.name, this.look, this.total);

  final String name;
  final TextLook look;
  final int total;
  int matched = 0;
  int aliased = 0;
  int text = 0;
  int textMatched = 0;
  int get nonText => total - text;
  int get nonTextMatched => matched - textMatched;
  final Map<String, int> misses = {};
  final Map<TextLayout, int> layouts = {};
  final Map<TextLayout, int> rowLayouts = {};
  bool grid = false;
  BdRenderStyle? phase;
  int hatch = 0;
  int hatchWrong = 0;
  int subVis = 0;
  int subViIcons = 0;
  int subViIconsExact = 0;
  final List<String> subViMisses = [];
  int masked = 0;
  int maskedMatched = 0;
  final Map<(String, int, int), int> maskedMisses = {};
  int backgrounds = 0;
  int backgroundsAgree = 0;
  final Map<(int, int), int> backgroundMisses = {};

  /// The wrong pixels outside the mask under the equivalences, by the row that paints them, its part and the zone
  /// of its rect, and the pair of colors LabVIEW drew and the viewer drew.
  final Map<(String, String, String, int, int), int> causes = {};
  final List<String> wrong = [];
  int major = 0;
}

int _r(int c) => c >> 16 & 0xff;
int _g(int c) => c >> 8 & 0xff;
int _b(int c) => c & 0xff;

Uint32List _pixels(ByteData rgba, int width, int height) {
  final out = Uint32List(width * height);
  for (var i = 0; i < out.length; i++) {
    final a = rgba.getUint8(i * 4 + 3);
    var c = 0;
    for (var k = 0; k < 3; k++) {
      final v = rgba.getUint8(i * 4 + k);
      c = c << 8 | (v * a + 0xff * (0xff - a) + 0x7f) ~/ 0xff;
    }
    out[i] = c;
  }
  return out;
}

/// How LabVIEW drew the text of the labels: a black pixel between an orange and a blue fringe is ClearType; 64
/// gray levels or more is grayscale smoothing; a fifth or more of the neighbors of black pixels that blend toward
/// the background is smoothing of another kind; otherwise the text is bi-level.
TextLook textLook(
  Uint32List pic,
  int width,
  int height,
  List<LwPaint> paint,
  int ox,
  int oy,
) {
  final grays = <int>{};
  var edges = 0, blends = 0, ink = 0;
  for (final p in paint) {
    if (p.part != LwPaintPart.text) continue;
    final left = math.max(p.rect.left + ox, 0),
        right = math.min(p.rect.right + ox, width);
    final top = math.max(p.rect.top + oy, 0),
        bottom = math.min(p.rect.bottom + oy, height);
    if (right <= left || bottom <= top) continue;
    final counts = <int, int>{};
    for (var y = top; y < bottom; y++) {
      for (var x = left; x < right; x++) {
        final c = pic[y * width + x];
        counts[c] = (counts[c] ?? 0) + 1;
        if (_r(c) == _g(c) &&
            _g(c) == _b(c) &&
            c != _black &&
            c != _white &&
            c != _gridGray)
          grays.add(c);
      }
    }
    final background = counts.entries
        .reduce((a, b) => b.value > a.value ? b : a)
        .key;
    for (var y = top; y < bottom; y++) {
      for (var x = left + 1; x < right - 1; x++) {
        if (pic[y * width + x] != _black) continue;
        ink++;
        final l = pic[y * width + x - 1], r = pic[y * width + x + 1];
        if (_r(l) >= _b(l) + _fringeLead && _b(r) >= _r(r) + _fringeLead)
          return TextLook.clearType;
        for (final n in [l, r]) {
          if (n == _black) continue;
          edges++;
          if (n != background &&
              _r(n) <= _r(background) &&
              _g(n) <= _g(background) &&
              _b(n) <= _b(background)) {
            blends++;
          }
        }
      }
    }
  }
  if (grays.length >= _grayscaleLevels) return TextLook.grayscale;
  if (ink == 0) return TextLook.none;
  if (blends * 100 >= edges * _blendedPercent) return TextLook.blended;
  return TextLook.bilevel;
}

ui.Rect? _inkBox(Uint32List px, int width, int l, int t, int r, int b) {
  final counts = <int, int>{};
  for (var y = t; y < b; y++) {
    for (var x = l; x < r; x++) {
      counts[px[y * width + x]] = (counts[px[y * width + x]] ?? 0) + 1;
    }
  }
  if (counts.isEmpty) return null;
  final background = counts.entries
      .reduce((a, c) => c.value > a.value ? c : a)
      .key;
  int? left, top, right, bottom;
  for (var y = t; y < b; y++) {
    for (var x = l; x < r; x++) {
      if (px[y * width + x] == background) continue;
      left = math.min(left ?? x, x);
      right = math.max(right ?? x, x);
      top ??= y;
      bottom = y;
    }
  }
  return left == null
      ? null
      : ui.Rect.fromLTRB(
          left.toDouble(),
          top!.toDouble(),
          right! + 1.0,
          bottom! + 1.0,
        );
}

TextLayout _layoutOf(ui.Rect? labview, ui.Rect? ours) {
  if (labview == null || ours == null) {
    return labview == null && ours == null
        ? TextLayout.agrees
        : labview == null
        ? TextLayout.extra
        : TextLayout.missing;
  }
  bool near(double a, double b) => (a - b).abs() <= _layoutSlack;
  if (!near(labview.width, ours.width)) return TextLayout.width;
  if (!near(labview.height, ours.height)) return TextLayout.height;
  if (!near(labview.left, ours.left) || !near(labview.top, ours.top)) {
    return TextLayout.origin;
  }
  return TextLayout.agrees;
}

/// The kinds of object whose area shows the grid inside it.
const Set<LwObjectKind> _seesThrough = {
  LwObjectKind.frame,
  LwObjectKind.loop,
  LwObjectKind.caseStructure,
  LwObjectKind.flatSequence,
  LwObjectKind.inPlaceElementStructure,
};

/// Whether the picture shows the diagram's grid of [spacing], whether as marks, and the grays its lines and its column
/// and row 0 darken what lies under them by: of the points of the content where lines on its multiples cross and no
/// row other than a wire or a structure paints, at least [_gridLeast], at least half are a light gray with white in
/// the middle of the cell beyond them; the grays are the most common of those on the lines and on the axes; it shows
/// marks where most of those have white two pixels along the line beyond them.
({bool shown, bool marks, ui.Color line, ui.Color axis}) gridOf(
  Uint32List pic,
  int width,
  List<LwPaint> paint,
  ui.Rect box,
  int ox,
  int oy,
  int spacing,
) {
  const none = (
    shown: false,
    marks: false,
    line: kBdGridLine,
    axis: kBdGridMajor,
  );
  if (spacing <= 0) return none;
  var points = 0, crossings = 0, marked = 0;
  final lines = <int, int>{}, axes = <int, int>{};
  bool isAxis(int at) =>
      at == 0 ||
      (spacing <= kBdGridMajorMost && at % (spacing * kBdGridMajorEvery) == 0);
  int at(int h, int v) => h + ox < box.right && v + oy < box.bottom
      ? pic[(v + oy) * width + h + ox]
      : _white;
  for (
    var v = ((box.top - oy) / spacing).ceil() * spacing;
    v + oy < box.bottom;
    v += spacing
  ) {
    for (
      var h = ((box.left - ox) / spacing).ceil() * spacing;
      h + ox < box.right;
      h += spacing
    ) {
      final covered = paint.any(
        (p) =>
            p.object.wire == null &&
            !_seesThrough.contains(p.object.kind) &&
            h >= p.rect.left &&
            h < p.rect.right &&
            v >= p.rect.top &&
            v < p.rect.bottom,
      );
      if (covered) continue;
      points++;
      final c = at(h, v);
      final half = spacing ~/ 2;
      if (_r(c) != _g(c) ||
          _g(c) != _b(c) ||
          _r(c) < _gridDarkest ||
          c == _white ||
          at(h + half, v + half) != _white)
        continue;
      crossings++;
      final tally = isAxis(h) || isAxis(v) ? axes : lines;
      tally[c] = (tally[c] ?? 0) + 1;
      if (at(h + 2, v) == _white) marked++;
    }
  }
  final shown = points >= _gridLeast && crossings * 2 >= points;
  if (!shown) return none;
  ui.Color? most(Map<int, int> t) => t.isEmpty
      ? null
      : ui.Color(
          0xff000000 |
              t.entries.reduce((a, b) => b.value > a.value ? b : a).key,
        );
  return (
    shown: true,
    marks: marked * 2 > crossings,
    line: most(lines) ?? kBdGridLine,
    axis: most(axes) ?? kBdGridMajor,
  );
}

String _rowKey(LwPaint p) => switch (p.part) {
  LwPaintPart.picture ||
  LwPaintPart.whole => '${p.object.kind.name}:${p.object.class$.name}',
  LwPaintPart.functionIcon ||
  LwPaintPart.fill ||
  LwPaintPart.pattern => '${p.part.name}:${p.object.class$.name}',
  _ => p.part.name,
};

/// The index in [paint] of the row whose rect holds each pixel, a wire within two pixels of its runs: the last such
/// row in paint order, the whole rows of the objects whose area shows the grid taken before every other row so that
/// what they hold owns its pixels; -1 where none does. The rows of part text come last in paint order, so a pixel is
/// text exactly where it lies in the rect of one.
Int32List _owners(List<LwPaint> paint, int width, int height, int ox, int oy) {
  final owners = Int32List(width * height)..fillRange(0, width * height, -1);
  void fill(int l, int t, int r, int b, int row) {
    for (var y = math.max(t, 0); y < math.min(b, height); y++) {
      for (var x = math.max(l, 0); x < math.min(r, width); x++) {
        owners[y * width + x] = row;
      }
    }
  }

  bool seen(LwPaint p) =>
      p.part == LwPaintPart.whole &&
      p.object.class$ != LwObjectClass.xnode &&
      (_seesThrough.contains(p.object.kind) ||
          p.object.kind == LwObjectKind.structure);
  for (final k in [
    for (var k = 0; k < paint.length; k++)
      if (seen(paint[k])) k,
    for (var k = 0; k < paint.length; k++)
      if (!seen(paint[k])) k,
  ]) {
    final p = paint[k];
    final wire = p.object.wire;
    if (p.part == LwPaintPart.whole && wire != null) {
      for (final s in wire.segments) {
        fill(
          math.min(s.from.h, s.to.h) + ox - _wireReach,
          math.min(s.from.v, s.to.v) + oy - _wireReach,
          math.max(s.from.h, s.to.h) + ox + _wireReach + 1,
          math.max(s.from.v, s.to.v) + oy + _wireReach + 1,
          k,
        );
      }
      continue;
    }
    fill(
      p.rect.left + ox,
      p.rect.top + oy,
      p.rect.right + ox,
      p.rect.bottom + oy,
      k,
    );
  }
  return owners;
}

String _ownerKey(LwPaint p) =>
    p.part == LwPaintPart.whole && p.object.wire != null ? 'wire' : _rowKey(p);

/// Where a pixel lies in the rect of the whole row of an object other than a wire, by its distance in from the
/// nearest edge: on the edge, in the 2 pixels inside it, in the 5 beyond those, or deeper; of a wire, what LabVIEW
/// last drew it as; none for another row.
String _zoneOf(LwPaint p, int x, int y) {
  if (p.object.wire case final w? when p.part == LwPaintPart.whole) {
    return w.broken
        ? 'broken'
        : '${w.lastSignalKind.code.name}/${w.lastSignalKind.depth}';
  }
  if (p.part != LwPaintPart.whole) return '-';
  final d = math.min(
    math.min(x - p.rect.left, p.rect.right - 1 - x),
    math.min(y - p.rect.top, p.rect.bottom - 1 - y),
  );
  return d <= 0
      ? 'edge'
      : d <= 2
      ? 'rim'
      : d <= 7
      ? 'band'
      : 'inside';
}

/// What lies under heap point [x], [y] where no row of [paint] does: `arrow line` within 3 pixels of the line between
/// the two pixels an arrow row names; else the smallest object whose area, or
/// whose terminal's area, holds the point, painted or not, as its class, the class of its owner, where the point lies
/// in its area as [_zoneOf] names it, and whether any row of [paint] is of it; else the same of the nearest such
/// object within 8 pixels, its zone `near2` or `near8`; `-` where none is.
String _beneath(DiagramScene table, List<LwPaint> paint, int x, int y) {
  for (final p in paint) {
    if (p.part != LwPaintPart.arrow) continue;
    final t = p.targetRect;
    final ax = t.left + 0.5, ay = t.top + 0.5;
    final bx = t.right + 0.5, by = t.bottom + 0.5;
    final dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy;
    if (len == 0) continue;
    final u = (((x + 0.5 - ax) * dx + (y + 0.5 - ay) * dy) / len).clamp(
      0.0,
      1.0,
    );
    final ex = ax + u * dx - x - 0.5, ey = ay + u * dy - y - 0.5;
    if (ex * ex + ey * ey <= 9) return 'arrow line';
  }
  LwObject? best;
  var least = 1 << 62;
  LwRect areaOf(LwObject o) => switch (o.terminalHolder?.area) {
    final t? when t.right > t.left && t.bottom > t.top => t,
    _ => o.area,
  };
  for (final o in table.objects) {
    final a = areaOf(o.model);
    if (x < a.left || x >= a.right || y < a.top || y >= a.bottom) continue;
    final size = (a.right - a.left) * (a.bottom - a.top);
    if (size < least) {
      least = size;
      best = o.model;
    }
  }
  if (best == null) {
    var near = 1 << 30;
    for (final o in table.objects) {
      final a = areaOf(o.model);
      if (a.right <= a.left || a.bottom <= a.top) continue;
      final dx = x < a.left ? a.left - x : (x >= a.right ? x - a.right + 1 : 0);
      final dy = y < a.top ? a.top - y : (y >= a.bottom ? y - a.bottom + 1 : 0);
      final d = math.max(dx, dy);
      if (d < near) {
        near = d;
        best = o.model;
      }
    }
    if (best == null || near > 8) return '-';
    return '${best.class$.name}<${best.owner?.class$.name ?? '-'}/near${near <= 2 ? 2 : 8}/${paint.any((p) => p.object == best) ? 'painted' : 'unpainted'}';
  }
  final a = areaOf(best);
  final d = math.min(
    math.min(x - a.left, a.right - 1 - x),
    math.min(y - a.top, a.bottom - 1 - y),
  );
  final zone = d <= 0
      ? 'edge'
      : d <= 2
      ? 'rim'
      : d <= 7
      ? 'band'
      : 'inside';
  final painted = paint.any((p) => p.object == best) ? 'painted' : 'unpainted';
  return '${best.class$.name}<${best.owner?.class$.name ?? '-'}/$zone/$painted';
}

/// The pixels left out of the masked score: the rect of every text row, the band of every wire of a LabVIEW class
/// other than LabVIEW Object, whose pens the class stores and the VI does not, and the rect of each terminal in its
/// color, the rect of each call of a VI whose icon is not resolved, above the rows its node draws, or only the square
/// of its icon where the paint list gives one, the square of each other icon row whose icon is not resolved, and the
/// pixels the outline of an attachment arrow covers only in part.
Uint8List _mask(
  List<LwPaint> paint,
  Map<int, ViIcon> subViIcons,
  DiagramScene table,
  int width,
  int height,
  int ox,
  int oy,
) {
  final mask = Uint8List(width * height);
  void box(int left, int top, int right, int bottom) {
    final t = math.max(top + oy, 0), b = math.min(bottom + oy, height);
    final l = math.max(left + ox, 0), r = math.min(right + ox, width);
    for (var y = t; y < b; y++) {
      mask.fillRange(y * width + l, y * width + math.max(l, r), 1);
    }
  }

  void fill(LwRect r, int bottom) => box(r.left, r.top, r.right, bottom);

  bool ownPens(LwObject wire) => switch (bdWireClass(wire)?.join(':')) {
    null || kBdRootClass => false,
    _ => true,
  };
  for (final p in paint) {
    if (p.part == LwPaintPart.arrow) {
      final outline = attachmentArrowOutline(p);
      if (outline == null) continue;
      final all = [...outline.shaft, ...outline.head];
      final l = all.map((o) => o.dx).reduce(math.min).floor();
      final t = all.map((o) => o.dy).reduce(math.min).floor();
      final r = all.map((o) => o.dx).reduce(math.max).ceil();
      final b = all.map((o) => o.dy).reduce(math.max).ceil();
      for (var y = t; y < b; y++) {
        for (var x = l; x < r; x++) {
          final part =
              _covered(outline.shaft, x, y) + _covered(outline.head, x, y);
          if (part > _coverageEpsilon && part < 1 - _coverageEpsilon) {
            box(x, y, x + 1, y + 1);
          }
        }
      }
    }
    if (p.part == LwPaintPart.text) fill(p.rect, p.rect.bottom);
    if (p.part == LwPaintPart.icon &&
        !subViIcons.containsKey(
          table.objects.firstWhere((o) => o.model == p.object).oid,
        ))
      fill(p.rect, p.rect.bottom);
    if (p.part == LwPaintPart.whole &&
        p.wire != null &&
        p.object.wire == null &&
        ownPens(p.wire!))
      fill(p.rect, p.rect.bottom);
    if (p.part == LwPaintPart.whole &&
        p.object.wire != null &&
        ownPens(p.object)) {
      final band = p.targetRect;
      for (final g in p.object.wire!.segments) {
        box(
          math.min(g.from.h, g.to.h) + band.top,
          math.min(g.from.v, g.to.v) + band.top,
          math.max(g.from.h, g.to.h) + band.bottom + 1,
          math.max(g.from.v, g.to.v) + band.bottom + 1,
        );
      }
    }
    if (p.part != LwPaintPart.whole || p.object.kind != LwObjectKind.subVi)
      continue;
    if (subViIcons.containsKey(
      table.objects.firstWhere((o) => o.model == p.object).oid,
    ))
      continue;
    final icon = paint
        .where((f) => f.part == LwPaintPart.icon && f.object == p.object)
        .firstOrNull;
    if (icon != null) {
      fill(icon.rect, icon.rect.bottom);
      continue;
    }
    var bottom = p.rect.bottom;
    for (final f in paint) {
      if (f.part == LwPaintPart.fill && f.object == p.object)
        bottom = math.min(bottom, f.rect.top);
    }
    fill(p.rect, bottom);
  }
  return mask;
}

const _coverageEpsilon = 1e-6;

/// The share of the pixel at [x], [y] that [polygon] covers.
double _covered(List<ui.Offset> polygon, int x, int y) {
  if (polygon.isEmpty) return 0;
  var pts = polygon;
  for (final (axis, bound, keepBelow) in [
    (0, x.toDouble(), false),
    (0, x + 1.0, true),
    (1, y.toDouble(), false),
    (1, y + 1.0, true),
  ]) {
    double c(ui.Offset o) => axis == 0 ? o.dx : o.dy;
    bool inside(ui.Offset o) => keepBelow ? c(o) <= bound : c(o) >= bound;
    final next = <ui.Offset>[];
    for (var k = 0; k < pts.length; k++) {
      final a = pts[k], b = pts[(k + 1) % pts.length];
      if (inside(a)) next.add(a);
      if (inside(a) != inside(b)) {
        final f = (bound - c(a)) / (c(b) - c(a));
        next.add(a + (b - a) * f);
      }
    }
    pts = next;
    if (pts.isEmpty) return 0;
  }
  var area = 0.0;
  for (var k = 0; k < pts.length; k++) {
    final a = pts[k], b = pts[(k + 1) % pts.length];
    area += a.dx * b.dy - b.dx * a.dy;
  }
  return area.abs() / 2;
}

/// The first major version of LabVIEW whose pictures draw the icons [_pointsRight] holds smoothed.
const _softenedFrom = 16;

/// Whether [art] is a triangle pointing right: the right end of its opaque region moves out and back two pixels from
/// row to row, one pixel at most twice.
bool _pointsRight(FunctionIconArt art) {
  final ends = <int>[];
  for (var y = 0; y < art.height; y++) {
    for (var x = art.width - 1; x >= 0; x--) {
      if (art.alpha[y * art.width + x] == 0) continue;
      ends.add(x);
      break;
    }
  }
  var ones = 0;
  for (var k = 1; k < ends.length; k++) {
    final step = (ends[k] - ends[k - 1]).abs();
    if (step != 1 && step != 2) return false;
    if (step == 1) ones++;
  }
  return ends.length > 1 && ones <= 2;
}

/// The soft edge of each function icon row whose held picture [_pointsRight]: the opaque pixels that touch, by side
/// or corner, a pixel of another color or one outside the opaque region, and the pixels outside it that touch an
/// opaque one.
Uint8List _softEdges(
  List<LwPaint> paint,
  int width,
  int height,
  int ox,
  int oy,
) {
  final edges = Uint8List(width * height);
  for (final p in paint) {
    if (p.part != LwPaintPart.functionIcon) continue;
    final art = functionIconArt(p.icon);
    final w = art.width, h = art.height;
    if (!_pointsRight(art)) continue;
    int? colorAt(int x, int y) =>
        x < 0 || y < 0 || x >= w || y >= h || art.alpha[y * w + x] == 0
        ? null
        : art.rgba[(y * w + x) * 4] << 16 |
              art.rgba[(y * w + x) * 4 + 1] << 8 |
              art.rgba[(y * w + x) * 4 + 2];
    for (var y = -1; y <= h; y++) {
      for (var x = -1; x <= w; x++) {
        final own = colorAt(x, y);
        var soft = false;
        for (var dy = -1; dy <= 1 && !soft; dy++) {
          for (var dx = -1; dx <= 1 && !soft; dx++) {
            if (dx == 0 && dy == 0) continue;
            final other = colorAt(x + dx, y + dy);
            soft = own == null ? other != null : other != own;
          }
        }
        if (!soft) continue;
        final px = p.rect.left + x + ox, py = p.rect.top + y + oy;
        if (px >= 0 && py >= 0 && px < width && py < height) {
          edges[py * width + px] = 1;
        }
      }
    }
  }
  return edges;
}

/// The color sets a picture draws in: each set most of whose unmasked pixels painted in a color of the set are drawn
/// in its color.
List<BdColorSet> colorSetsOf(
  Uint32List pic,
  Uint32List ours,
  Uint8List mask,
  int width,
  ui.Rect box,
) => [
  for (final set in BdColorSet.values)
    if (_drawsIn(set, pic, ours, mask, width, box)) set,
];

bool _drawsIn(
  BdColorSet set,
  Uint32List pic,
  Uint32List ours,
  Uint8List mask,
  int width,
  ui.Rect box,
) {
  var keyed = 0, drawn = 0;
  for (var y = box.top.toInt(); y < box.bottom.toInt(); y++) {
    for (var x = box.left.toInt(); x < box.right.toInt(); x++) {
      final i = y * width + x;
      if (mask[i] != 0 || !set.drawn.containsKey(ours[i])) continue;
      keyed++;
      if (set.same(pic[i], ours[i])) drawn++;
    }
  }
  return drawn * 2 > keyed;
}

int _modeOf(Uint32List px, int width, int l, int t, int r, int b) {
  final counts = <int, int>{};
  for (var y = t; y < b; y++) {
    for (var x = l; x < r; x++) {
      final c = BdColors.canonicalRgb(px[y * width + x]);
      counts[c] = (counts[c] ?? 0) + 1;
    }
  }
  return counts.entries.reduce((a, c) => c.value > a.value ? c : a).key;
}

BdRenderStyle? _phaseOf(
  DiagramScene table,
  ui.Image rendered,
  Uint32List pic,
  int width,
  int height,
  int ox,
  int oy,
) {
  final rgba = Uint8List(width * height * 4);
  for (var i = 0; i < pic.length; i++) {
    rgba[i * 4] = _r(pic[i]);
    rgba[i * 4 + 1] = _g(pic[i]);
    rgba[i * 4 + 2] = _b(pic[i]);
  }
  final scene = BdScene(table);
  try {
    final raster = BdRaster(image: rendered, content: ui.Rect.zero, scale: 1);
    final registration = BdRegistration(
      scale: 1,
      dx: ox.toDouble(),
      dy: oy.toDouble(),
    );
    final style = derivePictureStyle(
      scene: scene,
      raster: raster,
      registration: registration,
      referenceRgba: rgba,
      width: width,
      height: height,
    );
    return style.picturePhase == kNoHatchOffset &&
            style.penPhase == kNoHatchOffset
        ? null
        : style;
  } finally {
    scene.dispose();
  }
}

const _hatchRow = 'pattern:caseStructure';

String _phaseText(BdRenderStyle? s) =>
    s == null ? '0' : '${s.picturePhase.x},${s.picturePhase.y}';

Future<ui.Image> _render(
  DiagramScene table,
  int width,
  int height,
  int ox,
  int oy,
  Map<int, ViIcon> subViIcons,
  int? gridSpacing, {
  bool gridMarks = false,
  ui.Color gridLine = kBdGridLine,
  ui.Color gridAxis = kBdGridMajor,
  BdRenderStyle style = const BdRenderStyle(),
}) async {
  final scene = BdScene(table);
  final facades = await objectImagesOf(table);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(
    recorder,
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  );
  BdDiagramPainter(
    scene: scene,
    origin: ui.Offset(-ox.toDouble(), -oy.toDouble()),
    objectImages: facades,
    subViIcons: subViIcons,
    drawDotGrid: false,
    gridSpacing: gridSpacing,
    gridMarks: gridMarks,
    gridLine: gridLine,
    gridAxis: gridAxis,
    style: style,
  ).paint(canvas, ui.Size(width.toDouble(), height.toDouble()));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
    scene.dispose();
    for (final f in facades.values) {
      f.dispose();
    }
  }
}

Future<ui.Image> _sideBySide(
  Uint32List pic,
  Uint32List ours,
  List<_Scored> scored,
  int width,
  int height,
  ui.Rect box,
) async {
  final w = box.width.toInt(),
      h = box.height.toInt(),
      l = box.left.toInt(),
      t = box.top.toInt();
  final out = Uint8List(w * 3 * h * 4);
  void put(int x, int y, int c) {
    final i = (y * w * 3 + x) * 4;
    out[i] = _r(c);
    out[i + 1] = _g(c);
    out[i + 2] = _b(c);
    out[i + 3] = 0xff;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final a = pic[(y + t) * width + x + l], b = ours[(y + t) * width + x + l];
      put(x, y, a);
      put(x + w, y, b);
      final gray = 0xc0 + ((_r(a) + _g(a) + _b(a)) ~/ 3 >> 2);
      put(x + 2 * w, y, switch (scored[(y + t) * width + x + l]) {
        _Scored.right => gray << 16 | gray << 8 | gray,
        _Scored.wrong => 0xff0000,
        _Scored.masked => gray << 16 | gray << 8 | 0xff,
      });
    }
  }
  return imageFromRgba(out, w * 3, h);
}

/// The rect of the heap row [p] paints in its other form [form].
ui.Rect _otherRect(LwPaint p, LwCatalogForm form) {
  final left = (p.rect.left + form.left).toDouble(),
      top = (p.rect.top + form.top).toDouble();
  if (form.part == LwPaintPart.pattern) {
    final t = lwCatalog.patterns[form.other];
    return ui.Rect.fromLTWH(
      left,
      top,
      t.width.toDouble(),
      (t.letters.length ~/ t.width).toDouble(),
    );
  }
  final png = ByteData.sublistView(lwCatalog.pictures[form.other]);
  return ui.Rect.fromLTWH(
    left,
    top,
    png.getUint32(_pngWidthAt).toDouble(),
    png.getUint32(_pngWidthAt + 4).toDouble(),
  );
}

const _pngWidthAt = 16;

/// [ours], the render of the rows as painted, with each row the catalog gives another form taken from [formed], the
/// render of the rows in those forms, where of the pixels its two forms cover that the two renders draw differently
/// and [mask] leaves, the picture [pic] agrees with [formed] at some and with [ours] at none.
Uint32List _inDrawnForms(
  List<LwPaint> paint,
  Uint32List pic,
  Uint32List ours,
  Uint32List formed,
  Uint8List mask,
  List<BdColorSet> sets,
  int width,
  int height,
  int ox,
  int oy,
) {
  final regions = [
    for (final p in paint)
      if (bdOtherForm(p) case final form? when !p.flags.disabled)
        ui.Rect.fromLTRB(
          p.rect.left.toDouble(),
          p.rect.top.toDouble(),
          p.rect.right.toDouble(),
          p.rect.bottom.toDouble(),
        ).expandToInclude(_otherRect(p, form)),
  ];
  var out = ours;
  bool shownFormed(ui.Rect r) {
    var formedAgrees = false;
    for (var y = r.top.toInt() + oy; y < r.bottom.toInt() + oy; y++) {
      for (var x = r.left.toInt() + ox; x < r.right.toInt() + ox; x++) {
        if (x < 0 || y < 0 || x >= width || y >= height) continue;
        final i = y * width + x;
        if (mask[i] != 0 || sameInSets(formed[i], ours[i], sets)) continue;
        if (sameInSets(pic[i], ours[i], sets)) return false;
        formedAgrees = formedAgrees || sameInSets(pic[i], formed[i], sets);
      }
    }
    return formedAgrees;
  }

  for (final r in regions) {
    if (!shownFormed(r)) continue;
    if (identical(out, ours)) out = Uint32List.fromList(ours);
    for (var y = r.top.toInt() + oy; y < r.bottom.toInt() + oy; y++) {
      for (var x = r.left.toInt() + ox; x < r.right.toInt() + ox; x++) {
        if (x < 0 || y < 0 || x >= width || y >= height) continue;
        out[y * width + x] = formed[y * width + x];
      }
    }
  }
  return out;
}

Future<Measured?> measure(File file, {Directory? dump}) async {
  final bytes = file.readAsBytesSync();
  final LwDocument document;
  try {
    document = LwDocument.parse(bytes, source: LwDocSource.snippet);
  } on LwException {
    return null;
  }
  try {
    final vi = document.doc.vi;
    final snippet = document.doc.snippet;
    if (vi == null || snippet == null || vi.blockDiagram.root == null)
      return null;
    final status = vi.settings.status;
    if (status.evaluation ||
        status.student ||
        snippet.frame == LwSnippetFrame.none)
      return null;
    final image = await decodeImage(bytes);
    final width = image.width, height = image.height;
    final pic = _pixels((await image.toByteData())!, width, height);
    image.dispose();
    final ox = snippet.offsetH, oy = snippet.offsetV;
    final table = DiagramScene.of(document);
    if (_systemFonts) {
      await loadSystemFamilies({
        for (final o in table.objects) ?o.labelFontName,
      });
    }
    final paint = table.paint;
    final box = ui.Rect.fromLTRB(
      (snippet.content.left + ox).toDouble(),
      (snippet.content.top + oy).toDouble(),
      (snippet.content.right + ox).toDouble(),
      (snippet.content.bottom + oy).toDouble(),
    );
    final subViIcons = subViIconsByOid(
      table,
      resolveSubViIcons(file.path, subViWantedNamesOf(table), levelsUp: 0),
    );
    final grid = gridOf(
      pic,
      width,
      paint,
      box,
      ox,
      oy,
      vi.settings.diagramGrid,
    );
    final rendered = await _render(
      table,
      width,
      height,
      ox,
      oy,
      subViIcons,
      grid.shown ? vi.settings.diagramGrid : null,
      gridMarks: grid.marks,
      gridLine: grid.line,
      gridAxis: grid.axis,
    );
    final ours = _pixels((await rendered.toByteData())!, width, height);
    final style = _phaseOf(table, rendered, pic, width, height, ox, oy);
    rendered.dispose();
    var phasedOurs = ours;
    if (style != null) {
      final again = await _render(
        table,
        width,
        height,
        ox,
        oy,
        subViIcons,
        grid.shown ? vi.settings.diagramGrid : null,
        gridMarks: grid.marks,
        gridLine: grid.line,
        gridAxis: grid.axis,
        style: style,
      );
      phasedOurs = _pixels((await again.toByteData())!, width, height);
      again.dispose();
    }
    final owners = _owners(paint, width, height, ox, oy);
    final iconed = {
      for (final p in paint)
        if (p.part == LwPaintPart.picture) p.object,
    };
    final mask = _mask(paint, subViIcons, table, width, height, ox, oy);
    final soft = _softEdges(paint, width, height, ox, oy);
    final major = vi.version?.major ?? 0;
    if (major >= _softenedFrom) {
      for (var i = 0; i < mask.length; i++) {
        if (soft[i] != 0) mask[i] = 1;
      }
    }
    final name = file.path.substring(corpusVi.path.length + 1);
    final m =
        Measured(
            name,
            textLook(pic, width, height, paint, ox, oy),
            (box.width * box.height).toInt(),
          )
          ..grid = grid.shown
          ..phase = style
          ..major = vi.version?.major ?? 0;
    final sets = colorSetsOf(pic, phasedOurs, mask, width, box);
    if (paint.any((p) => bdOtherForm(p) != null)) {
      final other = await _render(
        table,
        width,
        height,
        ox,
        oy,
        subViIcons,
        grid.shown ? vi.settings.diagramGrid : null,
        gridMarks: grid.marks,
        gridLine: grid.line,
        gridAxis: grid.axis,
        style: (style ?? const BdRenderStyle()).withOtherForms(),
      );
      final formed = _pixels((await other.toByteData())!, width, height);
      other.dispose();
      phasedOurs = _inDrawnForms(
        paint,
        pic,
        phasedOurs,
        formed,
        mask,
        sets,
        width,
        height,
        ox,
        oy,
      );
    }
    final scored = List.filled(width * height, _Scored.right);
    for (var y = box.top.toInt(); y < box.bottom.toInt(); y++) {
      for (var x = box.left.toInt(); x < box.right.toInt(); x++) {
        final i = y * width + x;
        final row = owners[i] < 0 ? null : paint[owners[i]];
        final key = row == null ? _noRow : _ownerKey(row);
        final isText = key == _textRow;
        if (isText) m.text++;
        final terminal =
            row != null && row.object.class$ == LwObjectClass.panelTerminal;
        final same = terminal && row.rect.right - row.rect.left != 32
            ? sameInControlPicture(pic[i], phasedOurs[i], sets)
            : sameInSets(pic[i], phasedOurs[i], sets);
        if (same) m.aliased++;
        if (pic[i] == ours[i]) {
          m.matched++;
          if (isText) m.textMatched++;
        } else {
          m.misses[key] = (m.misses[key] ?? 0) + 1;
        }
        if (mask[i] != 0) {
          scored[i] = _Scored.masked;
          continue;
        }
        m.masked++;
        if (key == _hatchRow) {
          m.hatch++;
          if (!same) m.hatchWrong++;
        }
        if (same) {
          m.maskedMatched++;
        } else {
          final miss = (
            key,
            BdColors.canonicalRgb(pic[i]),
            BdColors.canonicalRgb(phasedOurs[i]),
          );
          m.maskedMisses[miss] = (m.maskedMisses[miss] ?? 0) + 1;
          final cause = (
            key,
            row?.part.name ?? '-',
            row == null
                ? _beneath(table, paint, x - ox, y - oy)
                : row.part == LwPaintPart.pattern &&
                      row.object.class$ == LwObjectClass.panelTerminal
                ? (row.rect.right - row.rect.left == 32
                      ? 'box'
                      : iconed.contains(row.object)
                      ? 'icon'
                      : 'unheld')
                : _zoneOf(row, x - ox, y - oy),
            miss.$2,
            miss.$3,
          );
          m.causes[cause] = (m.causes[cause] ?? 0) + 1;
          scored[i] = _Scored.wrong;
          if (dump != null && m.wrong.length < _wrongListed) {
            m.wrong.add(
              '${x - box.left.toInt()}\t${y - box.top.toInt()}\t${cause.$1}\t${cause.$2}\t${cause.$3}\t'
              '${cause.$4.toRadixString(16).padLeft(6, '0')}\t${cause.$5.toRadixString(16).padLeft(6, '0')}',
            );
          }
        }
      }
    }
    for (final p in paint) {
      if (p.part != LwPaintPart.whole ||
          p.object.class$ != LwObjectClass.subViCall) {
        continue;
      }
      m.subVis++;
      final o = table.objects.firstWhere((o) => o.model == p.object);
      if (!subViIcons.containsKey(o.oid)) continue;
      m.subViIcons++;
      var wrong = 0;
      for (var y = p.rect.top + oy; y < p.rect.bottom + oy; y++) {
        for (var x = p.rect.left + ox; x < p.rect.right + ox; x++) {
          if (x < 0 || y < 0 || x >= width || y >= height) continue;
          if (pic[y * width + x] != ours[y * width + x]) wrong++;
        }
      }
      if (wrong == 0) {
        m.subViIconsExact++;
      } else {
        m.subViMisses.add(
          '$name oid ${o.oid} ${p.rect.right - p.rect.left}x${p.rect.bottom - p.rect.top} wrong $wrong',
        );
      }
    }
    for (final p in paint) {
      final row = p.object.kind != LwObjectKind.label;
      if (p.part != LwPaintPart.text ||
          (row
              ? p.object.terminalHolder == null &&
                    p.object.propertyNode == null &&
                    p.object.invokeNode == null
              : p.object.class$ != LwObjectClass.textLabel)) {
        continue;
      }
      final l = math.max(p.rect.left + ox, box.left.toInt()),
          t = math.max(p.rect.top + oy, box.top.toInt()),
          r = math.min(p.rect.right + ox, box.right.toInt()),
          b = math.min(p.rect.bottom + oy, box.bottom.toInt());
      if (r <= l || b <= t) continue;
      final background = (
        _modeOf(pic, width, l, t, r, b),
        _modeOf(ours, width, l, t, r, b),
      );
      m.backgrounds++;
      if (background.$1 == background.$2) {
        m.backgroundsAgree++;
      } else {
        m.backgroundMisses[background] =
            (m.backgroundMisses[background] ?? 0) + 1;
      }
      final layout = _layoutOf(
        _inkBox(pic, width, l, t, r, b),
        _inkBox(ours, width, l, t, r, b),
      );
      m.layouts[layout] = (m.layouts[layout] ?? 0) + 1;
      if (row) m.rowLayouts[layout] = (m.rowLayouts[layout] ?? 0) + 1;
    }
    if (dump != null) {
      final out = await _sideBySide(
        pic,
        phasedOurs,
        scored,
        width,
        height,
        box,
      );
      File(
        '${dump.path}/${name.replaceAll('/', '__')}',
      ).writeAsBytesSync(await imageToPng(out));
      out.dispose();
    }
    return m;
  } finally {
    document.release();
  }
}

String _percent(int part, int whole) =>
    '${(part * 100 / math.max(whole, 1)).toStringAsFixed(2)}%';

void main() {
  const dumpDir = String.fromEnvironment('PIXEL_DIR');
  const only = String.fromEnvironment('PIXEL_ONLY');
  testWidgets(
    'the viewer draws each unwatermarked snippet as its picture does, pixel for pixel',
    (tester) async {
      await loadRealTextFont();
      final dump = dumpDir.isEmpty
          ? null
          : (Directory(dumpDir)..createSync(recursive: true));
      final results = <Measured>[];
      await tester.runAsync(() async {
        if (_systemFonts) await loadSystemUiFont();
        for (final file in corpusFiles(corpusVi, '.png')) {
          if (only.isNotEmpty && !only.split(',').any(file.path.contains))
            continue;
          if (await measure(file, dump: dump) case final m?) {
            results.add(m);
          }
        }
      });
      final byLook = <TextLook, List<Measured>>{};
      for (final m in results) {
        (byLook[m.look] ??= []).add(m);
      }
      final lines = <String>[];
      for (final m in results) {
        final rows = <String, int>{};
        for (final e in m.maskedMisses.entries) {
          rows[e.key.$1] = (rows[e.key.$1] ?? 0) + e.value;
        }
        final top = rows.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        lines.add(
          '${m.look.name} ${m.matched}/${m.total} ${_percent(m.matched, m.total)} '
          'aliased ${m.aliased}/${m.total} ${_percent(m.aliased, m.total)} '
          'masked ${m.maskedMatched}/${m.masked} ${_percent(m.maskedMatched, m.masked)} '
          'non-text ${m.nonTextMatched}/${m.nonText} '
          'phase ${_phaseText(m.phase)} hatch ${m.hatchWrong}/${m.hatch} '
          'top ${top.take(3).map((e) => '${e.key.replaceAll(' ', '_')}=${e.value}').join(',')} ${m.name}',
        );
      }
      void summarize(String label, List<Measured> of) {
        final matched = of.fold(0, (s, m) => s + m.matched),
            total = of.fold(0, (s, m) => s + m.total);
        final exact = of.where((m) => m.matched == m.total).length;
        final text = of.fold(0, (s, m) => s + m.text),
            textMatched = of.fold(0, (s, m) => s + m.textMatched);
        final exactNonText = of
            .where((m) => m.nonTextMatched == m.nonText)
            .length;
        final aliased = of.fold(0, (s, m) => s + m.aliased);
        final causes = <String, int>{};
        for (final m in of) {
          for (final e in m.misses.entries) {
            causes[e.key] = (causes[e.key] ?? 0) + e.value;
          }
        }
        final ranked = causes.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        lines.add(
          '$label: ${of.length} snippets, $exact exact, $matched/$total ${_percent(matched, total)}, '
          '$aliased ${_percent(aliased, total)} with color aliases',
        );
        lines.add(
          '  text $textMatched/$text ${_percent(textMatched, text)}, non-text ${matched - textMatched}/${total - text} '
          '${_percent(matched - textMatched, total - text)}, $exactNonText exact on non-text',
        );
        final layouts = <TextLayout, int>{};
        for (final m in of) {
          for (final e in m.layouts.entries) {
            layouts[e.key] = (layouts[e.key] ?? 0) + e.value;
          }
        }
        final labels = layouts.values.fold(0, (s, n) => s + n);
        lines.add(
          '  text layout: ${layouts[TextLayout.agrees] ?? 0}/$labels labels agree; '
          '${[for (final l in TextLayout.values.skip(1)) '${l.name} ${layouts[l] ?? 0}'].join(', ')}',
        );
        final rows = <TextLayout, int>{};
        for (final m in of) {
          for (final e in m.rowLayouts.entries) {
            rows[e.key] = (rows[e.key] ?? 0) + e.value;
          }
        }
        lines.add(
          '  of them rows of nodes: ${rows[TextLayout.agrees] ?? 0}/${rows.values.fold(0, (s, n) => s + n)} agree; '
          '${[for (final l in TextLayout.values.skip(1)) '${l.name} ${rows[l] ?? 0}'].join(', ')}',
        );
        lines.add(
          '  grid shown in ${of.where((m) => m.grid).length}: '
          '${of.where((m) => m.grid).fold(0, (s, m) => s + m.matched)}/${of.where((m) => m.grid).fold(0, (s, m) => s + m.total)}',
        );
        lines.add(
          '  sub VI calls: ${of.fold(0, (s, m) => s + m.subVis)}, '
          '${of.fold(0, (s, m) => s + m.subViIcons)} with an icon from the project, '
          '${of.fold(0, (s, m) => s + m.subViIconsExact)} of them exact',
        );
        lines.add(
          '  misses: ${ranked.map((e) => '${e.key} ${e.value}').join(', ')}',
        );
        String hex(int c) => c.toRadixString(16).padLeft(6, '0');
        final belowGoal = of
            .where((m) => m.maskedMatched * 100 < m.masked * _goalPercent)
            .toSet();
        lines.add(
          '  masked: ${of.fold(0, (s, m) => s + m.maskedMatched)}/${of.fold(0, (s, m) => s + m.masked)}, '
          '${belowGoal.length} below $_goalPercent%, ${of.where((m) => m.maskedMatched == m.masked).length} exact; '
          'label backgrounds ${of.fold(0, (s, m) => s + m.backgroundsAgree)}/${of.fold(0, (s, m) => s + m.backgrounds)} agree',
        );
        if (label != 'all') return;
        final byRow = <String, int>{},
            byPair = <(int, int), int>{},
            byBoth = <(String, int, int), int>{};
        final held = <String, int>{};
        for (final m in of) {
          final mine = <String, int>{};
          for (final e in m.maskedMisses.entries) {
            byRow[e.key.$1] = (byRow[e.key.$1] ?? 0) + e.value;
            mine[e.key.$1] = (mine[e.key.$1] ?? 0) + e.value;
            byPair[(e.key.$2, e.key.$3)] =
                (byPair[(e.key.$2, e.key.$3)] ?? 0) + e.value;
            byBoth[e.key] = (byBoth[e.key] ?? 0) + e.value;
          }
          if (mine.isNotEmpty && belowGoal.contains(m)) {
            final top = mine.entries
                .reduce((a, b) => b.value > a.value ? b : a)
                .key;
            held[top] = (held[top] ?? 0) + 1;
          }
        }
        List<MapEntry<K, int>> byCount<K>(Map<K, int> map) =>
            map.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        for (final e in byCount(byRow).take(40)) {
          lines.add(
            '    masked row ${e.key} ${e.value}, the largest in ${held[e.key] ?? 0} below goal',
          );
        }
        for (final e in byCount(byPair).take(40)) {
          lines.add(
            '    masked pair labview ${hex(e.key.$1)} ours ${hex(e.key.$2)} ${e.value}',
          );
        }
        for (final e in byCount(byBoth).take(200)) {
          lines.add(
            '    masked ${e.key.$1} labview ${hex(e.key.$2)} ours ${hex(e.key.$3)} ${e.value}',
          );
        }
        final backgrounds = <(int, int), int>{};
        for (final m in of) {
          for (final e in m.backgroundMisses.entries) {
            backgrounds[e.key] = (backgrounds[e.key] ?? 0) + e.value;
          }
        }
        for (final e in byCount(backgrounds).take(20)) {
          lines.add(
            '    background labview ${hex(e.key.$1)} ours ${hex(e.key.$2)} ${e.value}',
          );
        }
      }

      summarize('all', results);
      for (final look in TextLook.values) {
        summarize(look.name, byLook[look] ?? const []);
      }
      for (final m in results) {
        lines.addAll(m.subViMisses.map((l) => 'subvi $l'));
      }
      if (dump != null) {
        File('${dump.path}/summary.txt').writeAsStringSync(lines.join('\n'));
        String hex(int c) => c.toRadixString(16).padLeft(6, '0');
        File('${dump.path}/causes.tsv').writeAsStringSync(
          [
            for (final m in results)
              for (final e in m.causes.entries)
                '${m.name}\t${e.key.$1}\t${e.key.$2}\t${e.key.$3}\t${hex(e.key.$4)}\t${hex(e.key.$5)}\t${e.value}\t${m.maskedMatched}\t${m.masked}\t${m.major}',
          ].join('\n'),
        );
        File('${dump.path}/wrong.tsv').writeAsStringSync(
          [
            for (final m in results)
              for (final w in m.wrong) '${m.name}\t$w',
          ].join('\n'),
        );
        File('${dump.path}/snippets.tsv').writeAsStringSync(
          [
            for (final m in results)
              '${m.name}\t${m.maskedMatched}\t${m.masked}\t${m.major}\t${m.look.name}',
          ].join('\n'),
        );
      }
      // ignore: avoid_print
      print(
        lines
            .where((l) => !l.startsWith(RegExp('[a-zA-Z]+ [0-9]| {4}')))
            .join('\n'),
      );
      if (only.isNotEmpty || _systemFonts) return;
      int sum(int Function(Measured) f) => results.fold(0, (s, m) => s + f(m));
      String lowest(
        int Function(Measured) matched,
        int Function(Measured) total,
      ) {
        final m = results.reduce(
          (a, b) => matched(b) * total(a) < matched(a) * total(b) ? b : a,
        );
        return '${matched(m)}/${total(m)}';
      }

      bool below(int matched, int total) =>
          matched * 100 < total * _goalPercent;
      expect(
        (
          [
            for (final look in TextLook.values) byLook[look]?.length ?? 0,
          ].join(' '),
          sum((m) => m.matched),
          sum((m) => m.layouts[TextLayout.agrees] ?? 0),
          lowest((m) => m.aliased, (m) => m.total),
          results.where((m) => below(m.aliased, m.total)).length,
          lowest((m) => m.maskedMatched, (m) => m.masked),
          results.where((m) => below(m.maskedMatched, m.masked)).length,
          results.where((m) => m.maskedMatched == m.masked).length,
          '${sum((m) => m.backgroundsAgree)}/${sum((m) => m.backgrounds)}',
        ),
        (
          '55 612 16 2 5',
          143395696,
          5480,
          '14240/21942',
          269,
          '18256/19588',
          3,
          279,
          '5960/5999',
        ),
      );
    },
  );
}
