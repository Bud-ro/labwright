import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';

import 'images_view.dart';
import 'rsrc_facts.dart';
import 'vi_icon.dart';

final class EmbeddedPng {
  const EmbeddedPng({
    required this.tag,
    required this.index,
    required this.width,
    required this.height,
    required this.bytes,
    this.picture,
  });

  final String tag;
  final int index;
  final int width;
  final int height;
  final Uint8List bytes;
  final int? picture;
}

final class EmbeddedRaster {
  EmbeddedRaster({
    required this.tag,
    required this.width,
    required this.height,
    required this.depth,
    required this.pixels,
  });

  final String tag;
  final int width;
  final int height;
  final int depth;
  final Uint8List pixels;

  late final Uint8List png = encodeQuickTimeRasterPng(
    width,
    height,
    depth,
    pixels,
  );
}

final class ViImages {
  const ViImages({
    this.pngs = const [],
    this.icons = const [],
    this.rasters = const [],
  });

  factory ViImages.of(RsrcDocument doc) {
    final pictures = doc.pictures;
    final rasters = doc.quicktimeImages;
    return ViImages(
      pngs: [
        for (var p = 0; p < pictures.length; p++)
          if (pictures.form(p) == LwPictureForm.png.value)
            if (doc.extentOf(LwTable.pictures, p) case final extent
                when extent != lwNone)
              EmbeddedPng(
                tag: doc.sectionTag(pictures.section(p)),
                index: doc.sections.id(pictures.section(p)),
                width: pictures.width(p),
                height: pictures.height(p),
                bytes: Uint8List.sublistView(
                  doc.inflatedImage(),
                  doc.extents.at(extent),
                  doc.extents.at(extent) + doc.extents.len(extent),
                ),
                picture: p,
              ),
      ],
      icons: iconsOf(doc),
      rasters: [
        for (var q = 0; q < rasters.length; q++)
          EmbeddedRaster(
            tag: doc.sectionTag(rasters.section(q)),
            width: rasters.width(q),
            height: rasters.height(q),
            depth: rasters.depth(q),
            pixels: Uint8List.fromList(doc.bytes(rasters.pixels(q))),
          ),
      ],
    );
  }

  final List<EmbeddedPng> pngs;
  final List<ViIcon> icons;
  final List<EmbeddedRaster> rasters;

  bool get isEmpty => pngs.isEmpty && icons.isEmpty && rasters.isEmpty;

  int get count => pngs.length + icons.length + rasters.length;

  void rasterise() {
    for (final raster in rasters) {
      raster.png;
    }
  }

  ViIcon? get bestIcon => icons.firstOrNull;
}
