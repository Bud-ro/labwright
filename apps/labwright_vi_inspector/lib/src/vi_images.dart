import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'vi_icon.dart';

final class EmbeddedPng {
  const EmbeddedPng({required this.label, required this.bytes});

  final String label;
  final Uint8List bytes;
}

final class ViImages {
  const ViImages({this.pngs = const [], this.icons = const []});

  factory ViImages.of(LwDoc doc) => ViImages(
    pngs: [
      for (final p in doc.vi?.pictures ?? const <LwPicture>[])
        EmbeddedPng(
          label: 'picture ${p.id}',
          bytes: Uint8List.fromList(p.file),
        ),
      for (final i in doc.vi?.images ?? const <LwImage>[])
        if (i.form == LwImageForm.png)
          EmbeddedPng(
            label: 'image ${i.id} · ${i.width}×${i.height}',
            bytes: Uint8List.fromList(i.data),
          ),
    ],
    icons: iconsOf(doc),
  );

  final List<EmbeddedPng> pngs;
  final List<ViIcon> icons;

  bool get isEmpty => pngs.isEmpty && icons.isEmpty;

  int get count => pngs.length + icons.length;

  ViIcon? get bestIcon => icons.firstOrNull;
}
