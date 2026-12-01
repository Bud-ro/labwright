import 'dart:convert';
import 'dart:typed_data';

import 'generated/block_views.dart';

const List<int> emptyPasswordDigest = [
  0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04, //
  0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e,
];

const int _macEpochYear = 1904;
const int _pointsPerInch = 72;
const int _printWordBytes = 4;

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
