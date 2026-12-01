import 'dart:convert';
import 'dart:typed_data';

import 'block_view.dart';
import 'doc/vi_doc.dart';
import 'generated/block_views.dart';
import 'generated/catalogue.dart';
import 'viparse.dart' show ViFormatException;

const List<int> emptyPasswordDigest = [
  0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04, //
  0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e,
];

const int _macEpochYear = 1904;
const int _pointsPerInch = 72;
const int _printWordBytes = 4;
const int _autoHandlesMenusMask = 1 << 2;

const int _predefinedFontSlots = 3;
const int _boldWeight = 1000;
const int _firstSlotDigit = 0x30;

const int _rgbDepth = 24;

extension ViChunkStreamFrame on ViChunkStream {
  int get width => switch (this) {
    ViPngStream(:final imageWidth) => imageWidth,
    ViMngStream(:final frameWidth) => frameWidth,
  };
  int get height => switch (this) {
    ViPngStream(:final imageHeight) => imageHeight,
    ViMngStream(:final frameHeight) => frameHeight,
  };
}

extension ViDataSpaceImageBody on ViDataSpaceImage {
  int get width => switch (this) {
    ViDataSpaceHeaderOnly(:final width) ||
    ViDataSpacePng(:final width) ||
    ViDataSpacePaddedPng(:final width) ||
    ViDataSpaceRaster(:final width) => width,
  };
  int get height => switch (this) {
    ViDataSpaceHeaderOnly(:final height) ||
    ViDataSpacePng(:final height) ||
    ViDataSpacePaddedPng(:final height) ||
    ViDataSpaceRaster(:final height) => height,
  };
  int get depth => switch (this) {
    ViDataSpaceHeaderOnly(:final depth) ||
    ViDataSpacePng(:final depth) ||
    ViDataSpacePaddedPng(:final depth) ||
    ViDataSpaceRaster(:final depth) => depth,
  };
  int? get pngOffset => switch (this) {
    ViDataSpacePng() => ViDataSpacePng.layout.minSize - ViPngStream.layout.minSize,
    ViDataSpacePaddedPng() => ViDataSpacePaddedPng.layout.minSize - ViPngStream.layout.minSize,
    ViDataSpaceHeaderOnly() || ViDataSpaceRaster() => null,
  };
  Uint8List get trailer => switch (this) {
    ViDataSpacePng(:final trailer) ||
    ViDataSpacePaddedPng(:final trailer) ||
    ViDataSpaceRaster(:final trailer) => trailer,
    ViDataSpaceHeaderOnly() => Uint8List(0),
  };
  Uint8List? get png => switch (pngOffset) {
    final at? => Uint8List.sublistView(view, at, view.lengthInBytes - trailer.length),
    null => null,
  };
  int? get pngWidth => switch (this) {
    ViDataSpacePng(:final imageWidth) || ViDataSpacePaddedPng(:final imageWidth) => imageWidth,
    ViDataSpaceHeaderOnly() || ViDataSpaceRaster() => null,
  };
  int? get pngHeight => switch (this) {
    ViDataSpacePng(:final imageHeight) || ViDataSpacePaddedPng(:final imageHeight) => imageHeight,
    ViDataSpaceHeaderOnly() || ViDataSpaceRaster() => null,
  };
}

ViDataSpaceRaster? rgbIconFromSections(Iterable<ViSection> sections) {
  for (final section in sections) {
    if (section.tag != BlockTag.dsim.tag) continue;
    try {
      if (ViDataSpaceImage.ofSection(section) case ViDataSpaceRaster(depth: _rgbDepth) && final raster) return raster;
    } on ViFormatException {
      continue;
    }
  }
  return null;
}

extension ViFontTableEntries on ViFontTable {
  int get nameTableOffset => ViFontTable.layout.minSize + ViFontEntry.layout.size! * fontCount;
  ViFontEntry? entryForRunFontId(int fontId) {
    final index = fontId + _predefinedFontSlots;
    return index >= 0 && index < entries.length ? entries[index] : null;
  }
}

extension ViFontEntryName on ViFontEntry {
  bool get hasName => nameOffset != unlocatedOffset;
  bool get isBold => weight == _boldWeight;
  bool get isPredefinedRef {
    final slot = name;
    if (slot == null || slot.length != 1) return false;
    final digit = slot.codeUnitAt(0) - _firstSlotDigit;
    return digit >= 0 && digit < _predefinedFontSlots;
  }
}

extension ViTagEntryName on ViTagEntry {
  String get name => String.fromCharCodes(nameBytes);
}

extension ViSaveRecordFlags on ViSaveRecord {
  bool get rendersWatermark =>
      statusFlagWord & (ViStatusFlag.evaluationWatermark.mask | ViStatusFlag.studentWatermark.mask) != 0;
  bool get autoHandlesMenus => flags12 & _autoHandlesMenusMask != 0;
}

extension ViStringBlockText on ViStringBlock {
  String get text => latin1.decode(body);
}

extension ViCoutRecordTime on ViCoutRecord {
  DateTime get time => DateTime.utc(_macEpochYear).add(Duration(seconds: timestamp));
}

extension ViPasswordRecordProtection on ViPasswordRecord {
  bool get isUnprotected {
    final digest = passwordDigest;
    for (var i = 0; i < digest.length; i++) {
      if (digest[i] != emptyPasswordDigest[i]) return false;
    }
    return true;
  }
}

extension ViNodeUidSetLookup on ViNodeUidSet {
  bool contains(int oid) {
    var low = 0, high = length;
    while (low < high) {
      final mid = (low + high) >> 1;
      final id = this[mid];
      if (id == oid) return true;
      if (id < oid) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return false;
  }
}

final class ViUidValue {
  const ViUidValue(this.uid, this.value);
  final int uid;
  final int value;
}

extension ViUidValueTablePairs on ViUidValueTable {
  int get pairCount => count ~/ 2;
  ViUidValue operator [](int index) => ViUidValue(wordAt(2 * index), wordAt(2 * index + 1));
}

extension ViPrintRecordPage on ViPrintRecord {
  int get length => view.lengthInBytes ~/ _printWordBytes;
  int operator [](int index) => view.getUint32(_printWordBytes * index, Endian.little);
  (int, int) get printablePixels => (printableHeightPixels, printableWidthPixels);
  (int, int) get printablePoints => (printableHeightPoints, printableWidthPoints);
  (double, double, double, double) get margins => (marginTop, marginLeft, marginBottom, marginRight);
  (double, double) get paperInches => (
    printableWidthPoints / _pointsPerInch + marginLeft + marginRight,
    printableHeightPoints / _pointsPerInch + marginTop + marginBottom,
  );
}

extension ViConditionalSymbolTexts on ViConditionalSymbols {
  List<String> get names => [for (final name in nameStrings) utf8.decode(name.text, allowMalformed: true)];
  List<String> get values => [for (final value in valueStrings) utf8.decode(value.text, allowMalformed: true)];
  Map<String, String> get symbols {
    final names = this.names, values = this.values;
    return {for (var i = 0; i < names.length; i++) names[i]: values[i]};
  }
}

extension ViTextRecordRuns on ViTextRecord {
  (int, int, int, int) get bounds => (top, left, bottom, right);
  Uint8List get header => Uint8List.sublistView(view, 0, ViTextRecord.layout.minSize);
  int get runCount => length;
  Uint8List runAt(int index) => this[index].text;
}

extension ViBookmarkListEmpty on ViBookmarkList {
  bool get isEmpty => tableA.isEmpty && tableB.isEmpty;
}
