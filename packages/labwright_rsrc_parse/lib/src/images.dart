/// The pictures a VI carries, collected from its decoded sections by [viImagesOf]: PNG streams
/// from `MNGI` and `DSIM`, the legacy 32×32 icon from `icl8`/`icl4`/`ICON`, and the QuickTime
/// rasters of `PICT` pictures.
library;

import 'dart:typed_data';

import 'block_derived.dart';
import 'block_tag.dart';
import 'blocks/PICT_picture.dart';
import 'blocks/icl8_icl4_ICON_icon.dart';
import 'container.dart' show fourCcWord;
import 'doc/native_doc.dart' show ImageAccounting, accountImageNative;
import 'doc/vi_doc.dart';
import 'generated/block_views.dart';
import 'generated/doc_tables.dart' show BlockFault;
import 'viparse.dart' show ViFormatException;

/// A PNG stream and the section it came from.
final class EmbeddedPng {
  const EmbeddedPng({
    required this.tag,
    required this.index,
    required this.bytes,
    required this.width,
    required this.height,
  });

  final String tag;

  final int index;

  final Uint8List bytes;

  final int width;

  final int height;
}

/// A QuickTime raster and the section it came from.
final class EmbeddedRaster {
  const EmbeddedRaster({required this.tag, required this.raster});

  final String tag;

  final ViQuickTimeRaster raster;
}

/// Every picture of a VI; [icons] is ordered deepest first, so [bestIcon] is the 8-bit icon
/// when the VI has one.
final class ViImages {
  const ViImages({this.pngs = const [], this.icons = const [], this.rasters = const []});

  final List<EmbeddedPng> pngs;

  final List<ViLegacyIcon> icons;

  final List<EmbeddedRaster> rasters;

  bool get isEmpty => pngs.isEmpty && icons.isEmpty && rasters.isEmpty;

  int get count => pngs.length + icons.length + rasters.length;

  ViLegacyIcon? get bestIcon => icons.isEmpty ? null : icons.first;
}

/// Collects the pictures of [sections]: a legacy icon section whose payload has the depth's
/// exact length, a `PICT` whose picture holds an uncompressed QuickTime raster, an `MNGI`
/// PNG stream, and a `DSIM` that carries a PNG after its raster header.
ViImages viImagesOf(Iterable<ViSection> sections) {
  final pngs = <EmbeddedPng>[];
  final icons = <ViLegacyIcon>[];
  final rasters = <EmbeddedRaster>[];
  for (final section in sections) {
    final payload = section.bytes;
    switch (BlockTag.of(section.tag)) {
      case BlockTag.icl8 || BlockTag.icl4 || BlockTag.icon:
        final depth = LegacyIconDepth.forTag(section.tag)!;
        if (payload.length == depth.byteLength) icons.add(ViLegacyIcon.ofSection(section));
      case BlockTag.pict:
        if (ViPictPicture(payload).quickTimeRaster case final raster?) {
          rasters.add(EmbeddedRaster(tag: section.tag, raster: raster));
        }
      case BlockTag.mngi:
        if (_decoded(() => ViChunkStream.ofSection(section)) case ViPngStream(:final imageWidth, :final imageHeight)) {
          pngs.add(
            EmbeddedPng(tag: section.tag, index: section.index, bytes: payload, width: imageWidth, height: imageHeight),
          );
        }
      case BlockTag.dsim:
        final image = _decoded(() => ViDataSpaceImage.ofSection(section));
        if (image?.png case final png?) {
          pngs.add(
            EmbeddedPng(
              tag: section.tag,
              index: section.index,
              bytes: png,
              width: image!.pngWidth!,
              height: image.pngHeight!,
            ),
          );
        }
      default:
        break;
    }
  }
  icons.sort((a, b) => b.depth.bits.compareTo(a.depth.bits));
  return ViImages(pngs: pngs, icons: icons, rasters: rasters);
}

T? _decoded<T>(T Function() view) {
  try {
    return view();
  } on ViFormatException {
    return null;
  }
}

/// Byte accounting of a picture block, or null for any other tag.
ImageAccounting? imageAccounting(String tag, Uint8List payload) {
  final blockTag = BlockTag.of(tag);
  if (blockTag != BlockTag.mngi && blockTag != BlockTag.dsim) return null;
  final counted = accountImageNative(fourCcWord(tag), payload);
  if (counted.fault != BlockFault.none) throw ViFormatException('$tag: ${counted.fault.name}');
  return counted;
}
