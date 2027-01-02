import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:super_clipboard/super_clipboard.dart';

abstract class ImageClipboard {
  Future<bool> copyPng(Uint8List pngBytes);
}

class SystemImageClipboard implements ImageClipboard {
  const SystemImageClipboard();

  @override
  Future<bool> copyPng(Uint8List pngBytes) async {
    final clipboard = SystemClipboard.instance;
    if (clipboard == null) return false;
    final item = DataWriterItem()..add(Formats.png(pngBytes));
    try {
      await clipboard.write([item]);
      return true;
    } catch (_) {
      return false;
    }
  }
}

Future<void> copyPngAndTell(
  BuildContext context,
  ImageClipboard clipboard,
  Uint8List pngBytes,
  String what,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await clipboard.copyPng(pngBytes);
  messenger?.showSnackBar(
    SnackBar(
      content: Text(ok ? 'Copied $what to clipboard' : 'Could not copy $what'),
      duration: const Duration(seconds: 2),
    ),
  );
}
