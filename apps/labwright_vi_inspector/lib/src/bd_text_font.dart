import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

String bdTextFontFamily = 'Selawik';

const String kBdSystemUiFamily = 'BdSystemUi';

const int kBdTextPpem = 12;

/// The size a font of a document holds where it sets none.
const int kBdUnsetFontSize = 0x8000;

final Map<int, int> _hintedRegular = Map.of(_kFallbackHintedRegular);
final Map<int, int> _hintedBold = Map.of(_kFallbackHintedBold);

const Map<int, int> _kFallbackHintedRegular = {0x43: 8, 0x6d: 11}; // C m
const Map<int, int> _kFallbackHintedBold = {0x65: 7}; // e

int? bdHintedAdvance(int rune, {required bool bold}) =>
    (bold ? _hintedBold : _hintedRegular)[rune];

double bdEmForCellHeight(int cellPx) =>
    (cellPx.clamp(4, 96) * 4 / 5).ceilToDouble();

List<String> get _systemFontDirs => [
  ?Platform.environment['LW_FONT_DIR'],
  r'C:\Windows\Fonts',
  '/mnt/c/Windows/Fonts',
];

/// The font families taken from the system, by the names labels give them; a label naming one is drawn in it.
final Set<String> bdSystemFamilies = {};

/// The family a label naming [name] is drawn in: the system's family of that name where it is loaded, else the
/// similar face [bdTextFontFamily].
String bdFamilyFor(String? name) =>
    name != null &&
        bdSystemFamilies.contains(name) &&
        name.toLowerCase() != _systemUiName
    ? name
    : bdTextFontFamily;

const String _systemUiName = 'segoe ui';

Future<bool> loadSystemUiFont() async {
  final files = await _systemFamilyFiles();
  final regular = files[_systemUiName];
  if (regular == null) return false;
  final loader = FontLoader(kBdSystemUiFamily);
  for (final path in regular) {
    final bytes = File(path).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    switch (_Sfnt.tryParse(bytes)?.subfamily(bytes)) {
      case 'Regular':
        _adoptHdmx(bytes, _hintedRegular);
      case 'Bold':
        _adoptHdmx(bytes, _hintedBold);
    }
  }
  await loader.load();
  bdTextFontFamily = kBdSystemUiFamily;
  return true;
}

/// Loads from the system each of [names] it holds a family of, for the labels that name it.
Future<void> loadSystemFamilies(Iterable<String> names) async {
  final wanted = {
    for (final n in names)
      if (!bdSystemFamilies.contains(n)) n,
  };
  if (wanted.isEmpty) return;
  final files = await _systemFamilyFiles();
  for (final name in wanted) {
    final paths = files[name.toLowerCase()];
    if (paths == null) continue;
    final loader = FontLoader(name);
    for (final path in paths) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
      );
    }
    await loader.load();
    bdSystemFamilies.add(name);
  }
}

Future<Map<String, List<String>>>? _familyFiles;

Future<Map<String, List<String>>> _systemFamilyFiles() =>
    _familyFiles ??= Isolate.run(() {
      for (final dir in _systemFontDirs) {
        final d = Directory(dir);
        if (!d.existsSync()) continue;
        final out = <String, List<String>>{};
        for (final f in d.listSync().whereType<File>()) {
          if (!f.path.toLowerCase().endsWith('.ttf')) continue;
          final family = _familyOfFile(f);
          if (family != null) (out[family.toLowerCase()] ??= []).add(f.path);
        }
        if (out.isNotEmpty) return out;
      }
      return const <String, List<String>>{};
    });

String? _familyOfFile(File file) {
  RandomAccessFile? raf;
  try {
    raf = file.openSync();
    final head = ByteData.sublistView(raf.readSync(12));
    if (head.lengthInBytes < 12) return null;
    final count = head.getUint16(4);
    final directory = ByteData.sublistView(raf.readSync(16 * count));
    for (var i = 0; i + 16 <= directory.lengthInBytes; i += 16) {
      if (directory.getUint32(i) != _nameTag) continue;
      raf.setPositionSync(directory.getUint32(i + 8));
      final table = raf.readSync(directory.getUint32(i + 12));
      return _englishName(table, 0, _NameId.family);
    }
  } on FileSystemException {
    return null;
  } on RangeError {
    return null;
  } finally {
    raf?.closeSync();
  }
  return null;
}

const int _nameTag = 0x6e616d65;

enum _NameId {
  family(1),
  subfamily(2);

  const _NameId(this.id);

  final int id;
}

const int _windowsPlatform = 3;
const int _englishUs = 0x409;

String? _englishName(Uint8List bytes, int table, _NameId which) {
  final data = ByteData.sublistView(bytes);
  final count = data.getUint16(table + 2);
  final strings = table + data.getUint16(table + 4);
  for (var i = 0; i < count; i++) {
    final at = table + 6 + 12 * i;
    if (data.getUint16(at) != _windowsPlatform ||
        data.getUint16(at + 4) != _englishUs ||
        data.getUint16(at + 6) != which.id) {
      continue;
    }
    final length = data.getUint16(at + 8);
    final offset = strings + data.getUint16(at + 10);
    return String.fromCharCodes([
      for (var k = 0; k + 1 < length; k += 2) data.getUint16(offset + k),
    ]);
  }
  return null;
}

void _adoptHdmx(Uint8List ttf, Map<int, int> into) {
  final face = _Sfnt.tryParse(ttf);
  final record = face?.hdmxRecord(kBdTextPpem);
  if (face == null || record == null) return;
  into.clear();
  final upem = face.unitsPerEm;
  face.forEachCmapEntry((rune, glyph) {
    if (glyph >= record.length) return;
    final hinted = record[glyph];
    if (hinted != (face.linearAdvance(glyph) * kBdTextPpem / upem).round()) {
      into[rune] = hinted;
    }
  });
}

class _Sfnt {
  _Sfnt._(this._bytes, this._data, this._tables);

  final Uint8List _bytes;
  final ByteData _data;
  final Map<String, int> _tables;

  static const Set<int> _sfntVersions = {0x00010000, 0x74727565, 0x4f54544f};

  static _Sfnt? tryParse(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    if (!_sfntVersions.contains(data.getUint32(0))) return null;
    final numTables = data.getUint16(4);
    if (12 + 16 * numTables > bytes.length) return null;
    final tables = <String, int>{};
    for (var i = 0; i < numTables; i++) {
      final at = 12 + 16 * i;
      final offset = data.getUint32(at + 8);
      if (offset >= bytes.length) continue;
      tables[String.fromCharCodes(bytes, at, at + 4)] = offset;
    }
    const needed = ['maxp', 'head', 'hhea', 'hmtx', 'cmap'];
    if (needed.any((t) => !tables.containsKey(t))) return null;
    return _Sfnt._(bytes, data, tables);
  }

  String? subfamily(Uint8List bytes) {
    final table = _tables['name'];
    return table == null ? null : _englishName(bytes, table, _NameId.subfamily);
  }

  int get _numGlyphs => _data.getUint16(_tables['maxp']! + 4);

  int get unitsPerEm => _data.getUint16(_tables['head']! + 18);

  Uint8List? hdmxRecord(int ppem) {
    final table = _tables['hdmx'];
    if (table == null) return null;
    final count = _data.getUint16(table + 2);
    final recordSize = _data.getUint32(table + 4);
    for (var i = 0; i < count; i++) {
      final at = table + 8 + i * recordSize;
      if (at + 2 + _numGlyphs > _bytes.length) return null;
      if (_data.getUint8(at) == ppem) {
        return Uint8List.sublistView(_bytes, at + 2, at + 2 + _numGlyphs);
      }
    }
    return null;
  }

  int linearAdvance(int glyph) {
    final numH = _data.getUint16(_tables['hhea']! + 34);
    final at = _tables['hmtx']! + 4 * (glyph < numH ? glyph : numH - 1);
    return _data.getUint16(at);
  }

  void forEachCmapEntry(void Function(int rune, int glyph) visit) {
    final table = _tables['cmap']!;
    final subtables = _data.getUint16(table + 2);
    int? best;
    for (var i = 0; i < subtables; i++) {
      final at = table + 4 + 8 * i;
      final platform = _data.getUint16(at);
      final encoding = _data.getUint16(at + 2);
      final offset = table + _data.getUint32(at + 4);
      if (platform == 3 && encoding == 1) best = offset;
      best ??= offset;
    }
    if (best == null || best + 14 > _bytes.length) return;
    if (_data.getUint16(best) != 4) return;
    final segX2 = _data.getUint16(best + 6);
    final ends = best + 14;
    final starts = ends + segX2 + 2;
    final deltas = starts + segX2;
    final ranges = deltas + segX2;
    for (var seg = 0; seg < segX2 ~/ 2; seg++) {
      final end = _data.getUint16(ends + 2 * seg);
      final start = _data.getUint16(starts + 2 * seg);
      final delta = _data.getInt16(deltas + 2 * seg);
      final rangeOffset = _data.getUint16(ranges + 2 * seg);
      for (var rune = start; rune <= end && rune != 0xFFFF; rune++) {
        int glyph;
        if (rangeOffset == 0) {
          glyph = (rune + delta) & 0xFFFF;
        } else {
          final at = ranges + 2 * seg + rangeOffset + 2 * (rune - start);
          if (at + 2 > _bytes.length) continue;
          glyph = _data.getUint16(at);
          if (glyph != 0) glyph = (glyph + delta) & 0xFFFF;
        }
        if (glyph != 0) visit(rune, glyph);
      }
    }
  }
}
