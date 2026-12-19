library;

import 'package:material_ui/material_ui.dart';

import 'vi_icon.dart';

class SpanInfo {
  SpanInfo({
    required this.offset,
    required this.length,
    required this.color,
    required this.title,
    required this.detail,
    this.depth = 0,
    this.swatch,
    this.display,
    this.inlinePreview,
  });
  final int offset;
  final int length;
  final Color color;
  final String title;
  final String detail;
  final int depth;
  final Color? swatch;
  final Widget? display;
  final String? inlinePreview;
}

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
  final ViIcon icon;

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

List<bool> legacyIconTransparency(ViIcon icon) {
  const dim = ViIcon.width;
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

const int kLegacyIconWhite = 0xFFFFFFFF;

void paintLegacyIcon(Canvas canvas, ViIcon icon, Rect rect) {
  const dim = ViIcon.width;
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
