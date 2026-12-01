library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:labwright_rsrc_parse/labwright_rsrc_parse.dart';

class SpanInfo {
  SpanInfo({
    required this.offset,
    required this.length,
    required this.lead,
    required this.color,
    required this.title,
    required this.detail,
    this.swatch,
    this.display,
    this.inlinePreview,
  });
  final int offset;
  final int length;
  final int lead;
  final Color color;
  final String title;
  final String detail;
  final Color? swatch;
  final Widget? display;

  final String? inlinePreview;
}

int readU16be(List<int> bytes, int at) => (bytes[at] << 8) | bytes[at + 1];
int readU32be(List<int> bytes, int at) =>
    (bytes[at] << 24) |
    (bytes[at + 1] << 16) |
    (bytes[at + 2] << 8) |
    bytes[at + 3];

const spanColorHeader = Color(0xFFD08BB0);
const spanColorUnframed = Color(0xFFE57373);
const spanColorObject = Color(0xFF9E7BE0);
const spanColorGroup = Color(0xFF8A8A8A);
const spanColorRect = Color(0xFF5C9BD6);
const spanColorString = Color(0xFF6FCF6F);
const spanColorContainer = Color(0xFF2BB8A8);
const spanColorAttr = Color(0xFFE8A33A);
const spanColorRef = Color(0xFF49C4D8);
const spanColorOther = Color(0xFFB0B0B0);

const int kHeapLengthWordBytes = 4;

Color spanColorOf(HeapSpanInfo info) => switch (info.kind) {
  HeapSpanKind.objectOpen => spanColorObject,
  HeapSpanKind.groupOpen || HeapSpanKind.groupClose => spanColorGroup,
  HeapSpanKind.reference => spanColorRef,
  HeapSpanKind.property => spanColorAttr,
  HeapSpanKind.other => spanColorOther,
  HeapSpanKind.record => switch (info.width) {
    HeapValueWidth.rect => spanColorRect,
    HeapValueWidth.text => spanColorString,
    _ =>
      info.opcode.shape == HeapShape.container
          ? spanColorContainer
          : spanColorOther,
  },
  HeapSpanKind.attribute => switch (info.attrKind) {
    HeapAttrKind.rectangle => spanColorRect,
    HeapAttrKind.stringBlob => spanColorString,
    HeapAttrKind.container => spanColorContainer,
    _ => spanColorAttr,
  },
};

SpanInfo heapLengthSpanInfo(Uint8List body) {
  final length = readU32be(body, 0);
  return SpanInfo(
    offset: 0,
    length: kHeapLengthWordBytes,
    lead: body[0],
    color: spanColorHeader,
    title: 'Heap content length (u32)',
    detail:
        'Size of the record stream that follows, whose walk begins at offset 4: = $length bytes.',
    inlinePreview: '$length B',
  );
}

SpanInfo unframedSpanInfo(Uint8List body, int stopped) {
  final length = body.length - stopped;
  return SpanInfo(
    offset: stopped,
    length: length,
    lead: body[stopped],
    color: spanColorUnframed,
    title: 'Unframed tail (lead 0x${body[stopped].toRadixString(16)})',
    detail:
        'The record walk stopped here: this lead byte\'s record family is not yet decoded. = $length bytes.',
    inlinePreview: '$length B',
  );
}

SpanInfo spanInfoOf(HeapSpanInfo info) {
  final confidence = info.confidence == null ? '' : ' (${info.confidence})';
  final (detail, swatch, display) = switch (info.value) {
    HeapRectValue(:final rect) => (
      '${info.detail} top ${rect.top}, left ${rect.left}, bottom ${rect.bottom}, right ${rect.right}  '
          '(${rect.width}×${rect.height}).',
      null,
      RectPreview(rect),
    ),
    HeapTextValue(:final text) => (info.detail, null, StringPreview(text)),
    HeapColorValue(:final rgb) => (
      rgb == null
          ? 'Colour: transparent.'
          : 'Colour #${rgb.toRadixString(16).padLeft(6, '0')}.',
      rgb == null ? null : Color(0xFF000000 | rgb),
      rgb == null ? null : ColorPreview(Color(0xFF000000 | rgb), rgb),
    ),
    HeapDoubleValue(:final value) => ('${info.detail} = $value', null, null),
    HeapNumberValue(:final value, :final ascii) => switch (info.kind) {
      HeapSpanKind.objectOpen ||
      HeapSpanKind.reference => ('${info.detail}$confidence', null, null),
      _ => (
        '${info.detail} = $value${ascii != null ? ' — ASCII "$ascii"' : ''}$confidence',
        null,
        null,
      ),
    },
    null => ('${info.detail}$confidence', null, null),
  };
  return SpanInfo(
    offset: info.offset,
    length: info.length,
    lead: info.lead,
    color: spanColorOf(info),
    title: info.title,
    detail: detail,
    swatch: swatch,
    display: display as Widget?,
  );
}

class RectPreview extends StatelessWidget {
  const RectPreview(this.r);
  final HeapRect r;
  @override
  Widget build(BuildContext context) {
    final width = r.width.abs().clamp(1, 200).toDouble();
    final height = r.height.abs().clamp(1, 80).toDouble();
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        border: Border.all(color: spanColorRect),
        color: spanColorRect.withValues(alpha: 0.15),
      ),
      alignment: Alignment.center,
      child: Text(
        '${r.width}×${r.height}',
        style: const TextStyle(fontSize: 10, color: Colors.white70),
      ),
    );
  }
}

class ColorPreview extends StatelessWidget {
  const ColorPreview(this.color, this.rgb);
  final Color color;
  final int rgb;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 40,
        height: 24,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: Colors.black26),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        '#${rgb.toRadixString(16).padLeft(6, '0')}',
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    ],
  );
}

Widget? iconPreview(String tag, Uint8List bytes) {
  if (tag != BlockTag.dsim.tag) return null;
  final ViDataSpaceImage image;
  try {
    image = ViDataSpaceImage(bytes);
  } on ViFormatException {
    return null;
  }
  if (image case ViDataSpaceRaster(depth: 24) && final icon) {
    return IconView(
      caption: '${icon.width}×${icon.height} · embedded 24-bit RGB picture',
      child: ViIconImage(icon: icon),
    );
  }
  return null;
}

class ViIconImage extends StatelessWidget {
  const ViIconImage({super.key, required this.icon, this.size = 160});
  final ViDataSpaceRaster icon;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: RgbIconPainter(icon)),
  );
}

class IconView extends StatelessWidget {
  const IconView({required this.caption, required this.child});
  final String caption;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: child,
      ),
      const SizedBox(height: 8),
      Text(caption, style: const TextStyle(color: Colors.grey, fontSize: 12)),
    ],
  );
}

class RgbIconPainter extends CustomPainter {
  RgbIconPainter(this.icon);
  final ViDataSpaceRaster icon;
  @override
  void paint(Canvas canvas, Size size) {
    final pw = size.width / icon.width, ph = size.height / icon.height;
    final paint = Paint();
    final rgb = icon.pixels;
    var k = 0;
    for (var y = 0; y < icon.height; y++) {
      for (var x = 0; x < icon.width; x++) {
        paint.color = Color.fromARGB(255, rgb[k], rgb[k + 1], rgb[k + 2]);
        k += 3;
        canvas.drawRect(
          Rect.fromLTWH(x * pw, y * ph, pw + 0.5, ph + 0.5),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant RgbIconPainter oldDelegate) => false;
}

class StringPreview extends StatelessWidget {
  const StringPreview(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(4),
    ),
    child: SelectableText(
      text,
      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
    ),
  );
}

class LegacyIconPainter extends CustomPainter {
  LegacyIconPainter(this.icon);
  final ViLegacyIcon icon;

  @override
  void paint(Canvas canvas, Size size) {
    paintLegacyIcon(canvas, icon, Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xFF888888),
    );
  }

  @override
  bool shouldRepaint(LegacyIconPainter old) => !identical(old.icon, icon);
}

/// The pixels of [icon] that LabVIEW leaves transparent on a diagram: the white region
/// reachable from the icon's edge. White pixels walled off by non-white ones stay opaque.
List<bool> legacyIconTransparency(ViLegacyIcon icon) {
  const dim = ViLegacyIconPixels.width;
  final transparent = List<bool>.filled(dim * dim, false);
  final stack = <int>[];
  for (var i = 0; i < dim; i++) {
    stack.addAll([i, (dim - 1) * dim + i, i * dim, i * dim + dim - 1]);
  }
  while (stack.isNotEmpty) {
    final index = stack.removeLast();
    final x = index % dim, y = index ~/ dim;
    if (transparent[index] || icon.argbAt(x, y) != kLegacyIconWhite) continue;
    transparent[index] = true;
    if (x > 0) stack.add(index - 1);
    if (x < dim - 1) stack.add(index + 1);
    if (y > 0) stack.add(index - dim);
    if (y < dim - 1) stack.add(index + dim);
  }
  return transparent;
}

/// The Mac palette's white, the colour LabVIEW treats as transparent at an icon's edge.
const int kLegacyIconWhite = 0xFFFFFFFF;

void paintLegacyIcon(Canvas canvas, ViLegacyIcon icon, Rect rect) {
  const dim = ViLegacyIconPixels.width;
  final transparent = legacyIconTransparency(icon);
  final cw = rect.width / dim;
  final ch = rect.height / dim;
  final paint = Paint();
  for (var y = 0; y < dim; y++) {
    for (var x = 0; x < dim; x++) {
      if (transparent[y * dim + x]) continue;
      paint.color = Color(icon.argbAt(x, y));
      canvas.drawRect(
        Rect.fromLTWH(
          rect.left + x * cw,
          rect.top + y * ch,
          cw + 0.5,
          ch + 0.5,
        ),
        paint,
      );
    }
  }
}
