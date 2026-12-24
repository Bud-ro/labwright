library;

import 'package:material_ui/material_ui.dart';

import 'vi_icon.dart';

const spanColorObject = Color(0xFF9E7BE0);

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
