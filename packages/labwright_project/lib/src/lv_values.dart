import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:labwright_rsrc/labwright_rsrc.dart';
import 'package:xml/xml.dart';

import 'lv_flattened_text.dart';

/// A LabVIEW version word, as a root's `LVVersion` spells it in hex and a flattened variant starts.
extension type const LvVersion(int word) {
  static LvVersion parse(String text) {
    final word = int.tryParse(text, radix: 16);
    if (word == null || word.toRadixString(16) != text) throw FormatException('not a version word: $text');
    return LvVersion(word);
  }

  /// Two decimal digits, one per nibble.
  int get major => (word >> 28 & 0xf) * 10 + (word >> 24 & 0xf);
  int get minor => word >> 20 & 0xf;
  int get patch => word >> 16 & 0xf;

  /// TODO: not yet decoded.
  int get unknown2 => word >> 8 & 0xff;

  /// TODO: not yet decoded.
  int get unknown3 => word & 0xff;
  String get text => word.toRadixString(16);
}

/// A `Path` property's value: components joined with `/`, a leading `/` when absolute.
final class LvPath {
  const LvPath(this.components, {this.absolute = false});
  factory LvPath.parse(String text) {
    final absolute = text.startsWith('/');
    final rest = absolute ? text.substring(1) : text;
    return LvPath(rest.isEmpty ? const [] : rest.split('/'), absolute: absolute);
  }
  final bool absolute;
  final List<String> components;
  String get text => '${absolute ? '/' : ''}${components.join('/')}';
}

/// A `Ref` property's value: the names of the project items from the project root down, each
/// after a `/`; no names when empty.
final class LvItemRef {
  const LvItemRef(this.names);
  factory LvItemRef.parse(String text) {
    if (text.isEmpty) return const LvItemRef([]);
    if (!text.startsWith('/')) throw FormatException('an item reference without a leading /: $text');
    return LvItemRef(text.substring(1).split('/'));
  }
  final List<String> names;
  String get text => names.map((name) => '/$name').join();
}

final class _Reader {
  _Reader(this.bytes) : view = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData view;
  var at = 0;
  void need(int n) {
    if (n < 0 || at + n > bytes.length) throw FormatException('$n bytes wanted at $at of ${bytes.length}');
  }

  int u32() {
    need(4);
    return view.getUint32((at += 4) - 4);
  }

  int i16() {
    need(2);
    return view.getInt16((at += 2) - 2);
  }

  int i32() {
    need(4);
    return view.getInt32((at += 4) - 4);
  }

  Uint8List take(int n) {
    need(n);
    return Uint8List.sublistView(bytes, at, at += n);
  }

  Uint8List counted() => take(u32());
  void end() {
    if (at != bytes.length) throw FormatException('${bytes.length - at} bytes past the end at $at');
  }
}

LwFlattenedValue _native(Uint8List bytes, LwFlattenedKind kind, [LvVersion version = const LvVersion(0)]) {
  try {
    return LwFlattenedValue.parse(bytes, kind, version.word);
  } on LwException catch (e) {
    throw FormatException('no flattened ${kind.name}: ${e.status.name}');
  }
}

final class _Writer {
  final _out = BytesBuilder();
  final _word = ByteData(4);
  void u8(int v) => _out.addByte(v);
  void u16(int v) => _out.add(Uint8List.sublistView(_word..setUint16(0, v), 0, 2));
  void u32(int v) => _out.add(Uint8List.sublistView(_word..setUint32(0, v), 0, 4));
  void i16(int v) => _out.add(Uint8List.sublistView(_word..setInt16(0, v), 0, 2));
  void i32(int v) => _out.add(Uint8List.sublistView(_word..setInt32(0, v), 0, 4));
  void bytes(List<int> b) => _out.add(b);
  void counted(List<int> b) {
    u32(b.length);
    bytes(b);
  }

  void packed(int v) {
    if (v < 0x8000) {
      u16(v);
    } else {
      u32(v | 0x80000000);
    }
  }

  Uint8List done() => _out.toBytes();
}

/// A flattened variant, the content of every `Bin` property: the [version] that saved it, its type
/// descriptors, the indices of its top-level types, and the data of its value; no attributes.
final class LvVariant {
  const LvVariant({required this.version, required this.types, required this.topTypes, required this.data});

  /// A variant whose value is the byte array [bytes].
  LvVariant.byteArray(this.version, Uint8List bytes)
    : types = byteArrayTypes,
      topTypes = const [1],
      data = (_Writer()..counted(bytes)).done();
  factory LvVariant.parse(Uint8List bytes) {
    final value = _native(bytes, LwFlattenedKind.variant);
    final variant = value.flattened.variant!;
    if (variant.attributes.isNotEmpty) throw const FormatException('a flattened variant with attributes');
    final view = ByteData.sublistView(bytes);
    var at = 8;
    final types = [
      for (var i = variant.types.length; i > 0; i--) Uint8List.sublistView(bytes, at, at += view.getUint16(at)),
    ];
    final type = variant.type;
    final topTypes = [if (type != null) variant.types.indexOf(type)];
    value.release();
    final version = LvVersion(view.getUint32(0));
    final head = LvVariant(version: version, types: types, topTypes: topTypes, data: Uint8List(0)).toBytes().length;
    final data = Uint8List.sublistView(bytes, head - 4, bytes.length - 4);
    return LvVariant(version: version, types: types, topTypes: topTypes, data: data);
  }
  factory LvVariant.parseText(String text) => LvVariant.parse(lvFlattenedTextBytes(text));

  /// The type descriptors of a byte array: type 0, a five-byte descriptor of type code 5, an
  /// unsigned byte, and its property byte; type 1, a twelve-byte descriptor of type code 0x40, an
  /// array of one dimension of variable size, of type 0.
  static final List<Uint8List> byteArrayTypes = [
    Uint8List.fromList([0, 5, 0, 5, 0]),
    Uint8List.fromList([0, 0x0c, 0, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0]),
  ];
  final LvVersion version;

  /// Each type descriptor's bytes, its length word first; read by the native RSRC library.
  final List<Uint8List> types;
  final List<int> topTypes;

  /// The flattened value; read by the native RSRC library.
  final Uint8List data;

  /// The types and value as the native RSRC library decodes them.
  LwVariant get decoded => _native(toBytes(), LwFlattenedKind.variant).flattened.variant!;

  /// The value when the variant holds a byte array; null otherwise.
  Uint8List? get byteArray {
    if (types.length != 2 || topTypes.length != 1 || topTypes.single != 1) return null;
    for (var t = 0; t < 2; t++) {
      if (!_same(types[t], byteArrayTypes[t])) return null;
    }
    if (data.length < 4 || ByteData.sublistView(data).getUint32(0) != data.length - 4) return null;
    return Uint8List.sublistView(data, 4);
  }

  Uint8List toBytes() {
    final w = _Writer()
      ..u32(version.word)
      ..u32(types.length);
    for (final type in types) {
      w.bytes(type);
    }
    w.packed(topTypes.length);
    for (final index in topTypes) {
      w.packed(index);
    }
    return (w
          ..bytes(data)
          ..u32(0))
        .done();
  }

  String toText() => lvFlattenedText(toBytes());
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A whole RSRC file, such as a class's private data control, starting `RSRC`; read by the native
/// RSRC library.
extension type LvRsrcFile._(Uint8List bytes) implements Object {
  factory LvRsrcFile(Uint8List bytes) {
    if (bytes.length < 4 || latin1.decode(Uint8List.sublistView(bytes, 0, 4)) != 'RSRC') {
      throw const FormatException('an RSRC file without its magic');
    }
    return LvRsrcFile._(bytes);
  }
}

/// A type pool as an RSRC file's `VCTP` section holds one: a word count of type descriptors, the
/// descriptors, then the top-level type count and indices as packed words; the descriptors are read
/// by the native RSRC library.
extension type LvTypePool._(Uint8List bytes) implements Object {
  factory LvTypePool(Uint8List bytes) => lvTypePoolOf(bytes, const LvVersion(0));
}

/// [bytes] as a type pool in the layout of the LabVIEW of [version], or of the newest where its word is 0.
LvTypePool lvTypePoolOf(Uint8List bytes, LvVersion version) {
  _native(bytes, LwFlattenedKind.typePool, version).release();
  return LvTypePool._(bytes);
}

/// A class's link to its parent class: the parent's qualified name, then a path record.
final class LvClassLink {
  const LvClassLink(this.qualifiedName, this.pathRecord);
  factory LvClassLink.parse(Uint8List bytes) {
    final value = _native(bytes, LwFlattenedKind.target);
    final names = value.flattened.target!.name.toList();
    value.release();
    var at = 4;
    for (var i = names.length; i > 0; i--) {
      at += 1 + bytes[at];
    }
    return LvClassLink(names, Uint8List.sublistView(bytes, at + (at & 1)));
  }
  final List<String> qualifiedName;

  /// The `PTH0` record, its magic and length word first; read by the native RSRC library.
  final Uint8List pathRecord;
  Uint8List toBytes() {
    final w = _Writer()..u32(qualifiedName.length);
    var length = 4;
    for (final name in qualifiedName) {
      final bytes = latin1.encode(name);
      w
        ..u8(bytes.length)
        ..bytes(bytes);
      length += 1 + bytes.length;
    }
    if (length.isOdd) w.u8(0);
    return (w..bytes(pathRecord)).done();
  }
}

/// An image as LabVIEW's image data cluster holds one: a reserved [imageType], the bits per pixel,
/// the pixels in raster order, a mask of one bit per pixel, the color table as `0x00RRGGBB`
/// words, and the bounding rectangle.
final class LvImage {
  const LvImage({
    this.imageType = 0,
    required this.depth,
    required this.image,
    required this.mask,
    required this.colors,
    this.top = 0,
    this.left = 0,
    required this.bottom,
    required this.right,
  });
  factory LvImage._read(_Reader r) => LvImage(
    imageType: r.i32(),
    depth: r.i32(),
    image: r.counted(),
    mask: r.counted(),
    colors: [for (var i = r.u32(); i > 0; i--) r.u32()],
    top: r.i16(),
    left: r.i16(),
    bottom: r.i16(),
    right: r.i16(),
  );
  final int imageType, depth, top, left, bottom, right;
  final Uint8List image, mask;
  final List<int> colors;
  int get width => right - left;
  int get height => bottom - top;

  /// The pixels as `0xAARRGGBB`, a masked-off pixel transparent; an image of depth 1 or 8 only.
  Uint32List argb() {
    if (depth != 1 && depth != 8) throw UnsupportedError('an image of depth $depth');
    final out = Uint32List(width * height);
    final stride = (width * depth + 7) >> 3;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final p = y * width + x;
        final index = depth == 8 ? image[y * stride + x] : image[y * stride + (x >> 3)] >> (7 - (x & 7)) & 1;
        final masked = mask.isNotEmpty && p >> 3 < mask.length && mask[p >> 3] >> (7 - (p & 7)) & 1 == 0;
        out[p] = masked ? 0 : 0xff000000 | colors[index] & 0xffffff;
      }
    }
    return out;
  }

  void _write(_Writer w) {
    w
      ..i32(imageType)
      ..i32(depth)
      ..counted(image)
      ..counted(mask)
      ..u32(colors.length);
    for (final color in colors) {
      w.u32(color);
    }
    w
      ..i16(top)
      ..i16(left)
      ..i16(bottom)
      ..i16(right);
  }
}

/// A library's icon, `NI.Lib.Icon`: the word length of the inflated images, then their zlib
/// stream; inflated, an image of depth 8 and one of depth 1.
final class LvIcon {
  const LvIcon(this.color, this.monochrome);
  factory LvIcon.parse(Uint8List bytes) {
    final r = _Reader(bytes);
    final length = r.u32();
    final inflated = Uint8List.fromList(_zlib.decode(r.take(bytes.length - 4)));
    if (inflated.length != length) throw FormatException('an icon of ${inflated.length} bytes, not $length');
    final images = _Reader(inflated);
    final icon = LvIcon(LvImage._read(images), LvImage._read(images));
    images.end();
    return icon;
  }
  final LvImage color, monochrome;

  /// The two images, inflated.
  Uint8List get images {
    final w = _Writer();
    color._write(w);
    monochrome._write(w);
    return w.done();
  }

  Uint8List toBytes() {
    final inflated = images;
    return (_Writer()
          ..u32(inflated.length)
          ..bytes(_zlib.encode(inflated)))
        .done();
  }

  static final _zlib = ZLibCodec();
}

/// [LvWirePen.mode]'s choices, in order.
enum LvPenMode { copy, or, exclusiveOr, bitClear, notCopy, notOr, norExclusiveOr, notBitClear }

/// [LvWirePen.style]'s choices, in order.
enum LvPenStyle { solid, dash, dot, dashDot, dashDotDot }

/// [LvWirePen.fillRule]'s choices, in order.
enum LvFillRule { evenOdd, winding }

/// [LvWirePen.endCaps]'s choices, in order.
enum LvEndCaps { defaultCaps, flat }

/// A class's wire pen, `NI.LVClass.CoreWirePen` or `NI.LVClass.EdgeWirePen`: a `Pen` cluster in
/// LabVIEW's XML flattening, lines ending in CR LF.
final class LvWirePen {
  const LvWirePen({
    required this.foreground,
    required this.background,
    required this.fillPattern,
    required this.width,
    this.mode = LvPenMode.copy,
    this.style = LvPenStyle.solid,
    this.fillRule = LvFillRule.evenOdd,
    this.endCaps = LvEndCaps.defaultCaps,
  });
  factory LvWirePen.parse(Uint8List bytes) {
    final text = latin1.decode(bytes);
    final values = [for (final match in _val.allMatches(text)) int.parse(match[1]!)];
    T choice<T>(List<T> choices, int at) =>
        values[at] < choices.length ? choices[values[at]] : throw FormatException('a wire pen choice ${values[at]}');
    if (values.length != 15) throw FormatException('a wire pen with ${values.length} values');
    final pen = LvWirePen(
      foreground: values[0],
      background: values[1],
      fillPattern: values.sublist(2, 10),
      width: values[10],
      mode: choice(LvPenMode.values, 11),
      style: choice(LvPenStyle.values, 12),
      fillRule: choice(LvFillRule.values, 13),
      endCaps: choice(LvEndCaps.values, 14),
    );
    if (pen._text != text) throw const FormatException('a wire pen not in the Pen cluster layout');
    return pen;
  }
  static final _val = RegExp(r'<Val>(-?\d+)</Val>');

  /// `0x00RRGGBB`.
  final int foreground, background;

  /// Eight rows of eight pixels, one byte each.
  final List<int> fillPattern;
  final int width;
  final LvPenMode mode;
  final LvPenStyle style;
  final LvFillRule fillRule;
  final LvEndCaps endCaps;
  LvWirePen copyWith({
    int? foreground,
    int? background,
    List<int>? fillPattern,
    int? width,
    LvPenMode? mode,
    LvPenStyle? style,
    LvFillRule? fillRule,
    LvEndCaps? endCaps,
  }) => LvWirePen(
    foreground: foreground ?? this.foreground,
    background: background ?? this.background,
    fillPattern: fillPattern ?? this.fillPattern,
    width: width ?? this.width,
    mode: mode ?? this.mode,
    style: style ?? this.style,
    fillRule: fillRule ?? this.fillRule,
    endCaps: endCaps ?? this.endCaps,
  );
  Uint8List toBytes() => latin1.encode(_text);
  String get _text {
    final out = StringBuffer();
    void line(String text) => out.write('$text\r\n');
    void scalar(String tag, String name, int value) {
      line('<$tag>');
      line('<Name>$name</Name>');
      line('<Val>$value</Val>');
      line('</$tag>');
    }

    void choice(String tag, String name, List<String> choices, int value) {
      line('<$tag>');
      line('<Name>$name</Name>');
      for (final c in choices) {
        line('<Choice>$c</Choice>');
      }
      line('<Val>$value</Val>');
      line('</$tag>');
    }

    line('<Cluster>');
    line('<Name>Pen</Name>');
    line('<NumElts>8</NumElts>');
    scalar('U32', 'Foreground Color', foreground);
    scalar('U32', 'Background Color', background);
    line('<Cluster>');
    line('<Name>Fill Pattern</Name>');
    line('<NumElts>8</NumElts>');
    for (var row = 0; row < 8; row++) {
      scalar('U8', 'Row $row', fillPattern[row]);
    }
    line('</Cluster>');
    scalar('I16', 'Width', width);
    choice('EW', 'Mode', _modes, mode.index);
    choice('EL', 'Style', _styles, style.index);
    choice('EL', 'Fill Rule', _fillRules, fillRule.index);
    choice('EL', 'End Caps', _endCaps, endCaps.index);
    line('</Cluster>');
    return out.toString();
  }

  static const _modes = [
    'Copy',
    'Or',
    'Exclusive Or',
    'Bit Clear',
    'Not Copy',
    'Not Or',
    'Nor Exclusive Or',
    'Not Bit Clear',
  ];
  static const _styles = ['Solid', 'Dash', 'Dot', 'Dash Dot', 'Dash Dot Dot'];
  static const _fillRules = ['Even Odd', 'Winding'];
  static const _endCaps = ['Default', 'Flat'];
}

/// A class's history, `NI.LVClass.Geneology`: a `String` element holding a `Name` and the value
/// in flattened text as `Val`.
final class LvGeneology {
  const LvGeneology(this.name, this.value);
  factory LvGeneology.parse(String markup) {
    final elements = XmlDocumentFragment.parse(markup).childElements.toList();
    final parts = elements.length == 1 && elements.single.name.local == 'String'
        ? elements.single.childElements.toList()
        : const <XmlElement>[];
    if (parts.length != 2 || parts[0].name.local != 'Name' || parts[1].name.local != 'Val') {
      throw const FormatException('a class history not in the String, Name, Val layout');
    }
    return LvGeneology(parts[0].innerText, lvFlattenedTextBytes(parts[1].innerText));
  }
  final String name;

  /// The class's history, its own qualified name and path record first; read by the native RSRC
  /// library.
  final Uint8List value;
  String get text => XmlElement(XmlName('String'), const [], [
    XmlElement(XmlName('Name'), const [], [if (name.isNotEmpty) XmlText(name)], false),
    XmlElement(XmlName('Val'), const [], [XmlText(lvFlattenedText(value))], false),
  ]).toXmlString();
}

/// The icon editor's layers, `NI_IconEditor`: the bytes in decimal, separated by spaces.
final class LvIconEditorData {
  const LvIconEditorData(this.bytes);
  factory LvIconEditorData.parse(String text) {
    final numbers = text.trim().split(' ').map(int.tryParse).toList();
    if (numbers.any((n) => n == null || n > 0xff) || numbers.join(' ') != text.trim()) {
      throw const FormatException('icon editor data that is not bytes in decimal');
    }
    return LvIconEditorData(Uint8List.fromList(numbers.cast<int>()));
  }

  /// Read by the native RSRC library, which decodes the icon editor's layers.
  final Uint8List bytes;
  String get text => bytes.join(' ');
}
