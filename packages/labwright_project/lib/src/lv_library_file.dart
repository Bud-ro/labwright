import 'dart:convert';
import 'dart:typed_data';

import 'lv_known_property.dart';
import 'lv_values.dart';
import 'lv_xml_text.dart';

/// The kinds of XML file LabVIEW keeps a library or a project in, by extension.
enum LvLibraryKind {
  library('lvlib', 'Library'),
  lvClass('lvclass', 'LVClass'),
  xControl('xctl', 'XControl'),
  xNode('xnode', 'XNode'),
  project('lvproj', 'Project');

  const LvLibraryKind(this.extension, this.rootElement);
  final String extension;

  /// The document's root element name.
  final String rootElement;
  static LvLibraryKind? ofPath(String path) {
    final dot = path.lastIndexOf('.');
    if (dot < 0) return null;
    final extension = path.substring(dot + 1).toLowerCase();
    for (final kind in values) {
      if (kind.extension == extension) return kind;
    }
    return null;
  }
}

/// The line break a file's structure uses; text inside a property keeps its own.
enum LvLineEnding {
  lf('\n'),
  crlf('\r\n');

  const LvLineEnding(this.text);
  final String text;
}

/// An `Item`'s `Type` attribute.
enum LvItemType {
  abilityVi('Ability VI'),
  build('Build'),
  classPrivateData('Class Private Data'),
  dependencies('Dependencies'),
  document('Document'),
  exe('EXE'),
  folder('Folder'),

  /// A library the owning class names as a friend, by its qualified name joined with `:`.
  friendedLibrary('Friended Library', isReference: true),
  friendsList('Friends List'),
  iioLadderDiagram('IIO Ladder Diagram'),
  installer('Installer'),
  library('Library', isLibrary: true),
  lvClass('LVClass', isLibrary: true),
  methodVi('Method VI'),
  myComputer('My Computer'),
  packedLibrary('Packed Library'),

  /// The class the owning class inherits from, by its qualified name joined with `:`.
  parent('Parent', isReference: true),
  parentLibraries('Parent Libraries'),
  propertyDefinition('Property Definition'),
  propertyFolder('Property Folder'),
  propertyVi('Property VI'),
  rtMyRio('RT myRIO'),

  /// A build specification under a real-time target, its type named by a GUID.
  rtBuildSpecification('{69A947D5-514E-4E75-818E-69657C0547D8}'),
  sourceDistribution('Source Distribution'),
  vi('VI'),
  xControl('XControl', isLibrary: true),
  zipFile('Zip File'),

  /// A type not listed here; the item's [LvItem.typeName] holds it.
  unknown('');

  const LvItemType(this.text, {this.isLibrary = false, this.isReference = false});
  final String text;

  /// Whether the item is a library file whose members' qualified names start with its own.
  final bool isLibrary;

  /// Whether the item names a library outside its owner rather than a member of it.
  final bool isReference;
  static final Map<String, LvItemType> _byText = {for (final type in values) type.text: type};
  static LvItemType of(String text) => _byText[text] ?? unknown;
}

/// A `Property`'s `Type` attribute, and the grammar of its text.
enum LvPropertyType<T extends Object> {
  binary<LvVariant>('Bin', LvVariant.parseText, _variantText),
  boolean<bool>('Bool', _parseBool, _toText),
  integer<int>('Int', _parseInt, _toText),
  path<LvPath>('Path', LvPath.parse, _pathText),
  reference<LvItemRef>('Ref', LvItemRef.parse, _refText),
  string<String>('Str', _identity, _identity),
  unsignedInteger<int>('UInt', _parseUnsigned, _toText),

  /// Markup, kept as written.
  xml<String>('Xml', _identity, _identity);

  const LvPropertyType(this.text, this._decode, this._encode);
  final String text;
  final T Function(String text) _decode;
  final String Function(T value) _encode;
  T decode(String text) => _decode(text);
  String encode(T value) => _encode(value);
  static final Map<String, LvPropertyType<Object>> _byText = {for (final type in values) type.text: type};

  /// The type a `Type` attribute names; null for one not listed here.
  static LvPropertyType<Object>? of(String text) => _byText[text];
}

String _variantText(LvVariant value) => value.toText();
String _pathText(LvPath value) => value.text;
String _refText(LvItemRef value) => value.text;
String _toText(Object value) => '$value';
String _identity(String text) => text;
bool _parseBool(String text) => switch (text) {
  'true' => true,
  'false' => false,
  _ => throw FormatException('not a Bool: $text'),
};
int _parseInt(String text) {
  final value = int.tryParse(text);
  if (value == null || '$value' != text) throw FormatException('not an Int: $text');
  return value;
}

int _parseUnsigned(String text) {
  final value = _parseInt(text);
  if (value < 0) throw FormatException('not a UInt: $text');
  return value;
}

/// One `Property`: its [name], its `Type` attribute as written, and its text, entities decoded
/// except in an [LvPropertyType.xml] property, whose markup is kept as written.
final class LvProperty {
  const LvProperty(this.name, this.typeName, this.text);

  /// The property [name] of [type] holding [value].
  LvProperty.of(this.name, LvPropertyType<Object> type, Object value) : typeName = type.text, text = type.encode(value);
  final String name, typeName, text;
  LvPropertyType<Object>? get type => LvPropertyType.of(typeName);

  /// The text decoded by its [type].
  Object get value => (type ?? (throw FormatException('a property of type $typeName'))).decode(text);
}

/// One `Item`: a member, a folder, a target, a build specification, …, with its own properties
/// and the items it encloses.
final class LvItem {
  LvItem({
    required this.name,
    required this.type,
    String? typeName,
    this.url,
    this.properties = const [],
    this.items = const [],
  }) : typeName = typeName ?? type.text;
  final String name;
  final LvItemType type;

  /// The `Type` attribute as written.
  final String typeName;

  /// The item's `URL` attribute, a path relative to the file taken as a directory or one starting
  /// at a LabVIEW directory such as `/<vilib>/`; null for an item that is only a grouping.
  final String? url;
  final List<LvProperty> properties;
  final List<LvItem> items;

  /// A copy with the fields given; a new [type] takes its own text unless [typeName] is given.
  LvItem copyWith({
    String? name,
    LvItemType? type,
    String? typeName,
    String? url,
    bool clearUrl = false,
    List<LvProperty>? properties,
    List<LvItem>? items,
  }) => LvItem(
    name: name ?? this.name,
    type: type ?? this.type,
    typeName: typeName ?? (type == null ? this.typeName : null),
    url: clearUrl ? null : url ?? this.url,
    properties: properties ?? this.properties,
    items: items ?? this.items,
  );
}

/// The order LabVIEW keeps properties in: characters other than letters and digits first, by
/// code, then digits, then letters, letters compared without case.
int lvComparePropertyNames(String a, String b) {
  int rank(int unit) => switch (unit) {
    >= 0x30 && <= 0x39 => 0x100 + unit,
    >= 0x41 && <= 0x5a => 0x200 + unit + 0x20,
    >= 0x61 && <= 0x7a => 0x200 + unit,
    _ => unit,
  };
  for (var i = 0; i < a.length && i < b.length; i++) {
    final order = rank(a.codeUnitAt(i)) - rank(b.codeUnitAt(i));
    if (order != 0) return order;
  }
  return a.length - b.length;
}

/// A LabVIEW library, class, XControl, XNode or project file: its root's properties and the item
/// tree, each node's properties before its items. Parsing and [toBytes] are pure; an edit returns
/// a new file. Items are addressed by their path of indices from the root, the root by `[]`.
final class LvLibraryFile {
  const LvLibraryFile({
    required this.kind,
    required this.version,
    this.lineEnding = LvLineEnding.crlf,
    this.properties = const [],
    this.items = const [],
  });

  /// Parses a file's bytes, UTF-8 with or without a byte order mark.
  factory LvLibraryFile.parse(Uint8List bytes) => _Parser(utf8.decode(bytes)).file();
  final LvLibraryKind kind;

  /// The root's `LVVersion`.
  final LvVersion version;
  final LvLineEnding lineEnding;
  final List<LvProperty> properties;
  final List<LvItem> items;

  /// The file as LabVIEW writes it: a byte order mark, the XML declaration, one element per line
  /// indented by a tab per level, an item without content closed in its start tag.
  Uint8List toBytes() {
    final eol = lineEnding.text;
    final out = StringBuffer("﻿<?xml version='1.0' encoding='UTF-8'?>$eol")
      ..write('<${kind.rootElement}${kind == LvLibraryKind.project ? ' Type="Project"' : ''}')
      ..write(' LVVersion="${version.text}">$eol');
    void node(List<LvProperty> properties, List<LvItem> items, String indent) {
      for (final p in properties) {
        final text = p.typeName == LvPropertyType.xml.text ? p.text : lvXmlEscape(p.text);
        out.write(
          '$indent<Property Name="${_attribute(p.name)}" Type="${_attribute(p.typeName)}">$text</Property>$eol',
        );
      }
      for (final item in items) {
        out.write('$indent<Item Name="${_attribute(item.name)}" Type="${_attribute(item.typeName)}"');
        if (item.url case final url?) out.write(' URL="${_attribute(url)}"');
        if (item.properties.isEmpty && item.items.isEmpty) {
          out.write('/>$eol');
        } else {
          out.write('>$eol');
          node(item.properties, item.items, '$indent\t');
          out.write('$indent</Item>$eol');
        }
      }
    }

    node(properties, items, '\t');
    out.write('</${kind.rootElement}>$eol');
    return utf8.encode(out.toString());
  }

  LvLibraryFile copyWith({
    LvLibraryKind? kind,
    LvVersion? version,
    LvLineEnding? lineEnding,
    List<LvProperty>? properties,
    List<LvItem>? items,
  }) => LvLibraryFile(
    kind: kind ?? this.kind,
    version: version ?? this.version,
    lineEnding: lineEnding ?? this.lineEnding,
    properties: properties ?? this.properties,
    items: items ?? this.items,
  );

  /// Every item, each after the item that encloses it, with its path.
  Iterable<({List<int> path, LvItem item})> get descendants sync* {
    Iterable<({List<int> path, LvItem item})> walk(List<LvItem> items, List<int> above) sync* {
      for (var i = 0; i < items.length; i++) {
        final path = [...above, i];
        yield (path: path, item: items[i]);
        yield* walk(items[i].items, path);
      }
    }

    yield* walk(items, const []);
  }

  LvItem itemAt(List<int> path) {
    if (path.isEmpty) throw ArgumentError.value(path, 'path', 'the root is not an item');
    var item = items[path.first];
    for (final index in path.skip(1)) {
      item = item.items[index];
    }
    return item;
  }

  LvLibraryFile replaceItemAt(List<int> path, LvItem item) => _editItems(path, (items) => items[path.last] = item);

  /// Inserts [item] so that it is at [path].
  LvLibraryFile insertItemAt(List<int> path, LvItem item) => _editItems(path, (items) => items.insert(path.last, item));
  LvLibraryFile removeItemAt(List<int> path) => _editItems(path, (items) => items.removeAt(path.last));

  /// The property [name] of the node at [at].
  LvProperty? property(String name, {List<int> at = const []}) {
    for (final p in _propertiesAt(at)) {
      if (p.name == name) return p;
    }
    return null;
  }

  /// The value of [known] on the node at [at]; null when the node has no such property.
  T? value<T extends Object>(LvKnownProperty<T> known, {List<int> at = const []}) {
    final p = property(known.name, at: at);
    return p == null ? null : known.decode(p.text);
  }

  /// Sets [property] on the node at [at], replacing the one of its name or adding it where LabVIEW
  /// orders it.
  LvLibraryFile withProperty(LvProperty property, {List<int> at = const []}) {
    final properties = [..._propertiesAt(at)];
    final same = properties.indexWhere((p) => p.name == property.name);
    if (same >= 0) {
      properties[same] = property;
    } else {
      final after = properties.indexWhere((p) => lvComparePropertyNames(p.name, property.name) > 0);
      properties.insert(after < 0 ? properties.length : after, property);
    }
    return _withPropertiesAt(at, properties);
  }

  /// Sets [known] to [value] on the node at [at]; a flattened value carries this file's [version].
  LvLibraryFile withValue<T extends Object>(LvKnownProperty<T> known, T value, {List<int> at = const []}) =>
      withProperty(LvProperty(known.name, known.type.text, known.encode(value, version)), at: at);
  LvLibraryFile withoutProperty(String name, {List<int> at = const []}) => _withPropertiesAt(at, [
    for (final p in _propertiesAt(at))
      if (p.name != name) p,
  ]);
  List<LvProperty> _propertiesAt(List<int> at) => at.isEmpty ? properties : itemAt(at).properties;
  LvLibraryFile _withPropertiesAt(List<int> at, List<LvProperty> properties) =>
      at.isEmpty ? copyWith(properties: properties) : replaceItemAt(at, itemAt(at).copyWith(properties: properties));
  LvLibraryFile _editItems(List<int> path, void Function(List<LvItem> siblings) edit) {
    if (path.isEmpty) throw ArgumentError.value(path, 'path', 'the root is not an item');
    List<LvItem> walk(List<LvItem> items, int depth) {
      final copy = [...items];
      if (depth == path.length - 1) {
        edit(copy);
      } else {
        copy[path[depth]] = copy[path[depth]].copyWith(items: walk(copy[path[depth]].items, depth + 1));
      }
      return copy;
    }

    return copyWith(items: walk(items, 0));
  }
}

String _attribute(String text) => lvXmlEscape(text, attribute: true);

final class _Parser {
  _Parser(String text) : text = text.startsWith('﻿') ? text.substring(1) : text;
  final String text;
  var at = 0;
  Never fail(String what) => throw FormatException(what, text, at);
  void space() {
    while (at < text.length) {
      final unit = text.codeUnitAt(at);
      if (unit != 0x20 && unit != 0x09 && unit != 0x0a && unit != 0x0d) return;
      at++;
    }
  }

  void expect(String literal) {
    if (!text.startsWith(literal, at)) fail('expected $literal');
    at += literal.length;
  }

  ({String name, Map<String, String> attributes, bool empty}) tag() {
    expect('<');
    final nameEnd = text.indexOf(RegExp(r'[\s/>]'), at);
    if (nameEnd < 0) fail('an unterminated tag');
    final name = text.substring(at, nameEnd);
    at = nameEnd;
    final attributes = <String, String>{};
    while (true) {
      space();
      final empty = text.startsWith('/>', at);
      if (empty || text.startsWith('>', at)) {
        at += empty ? 2 : 1;
        return (name: name, attributes: attributes, empty: empty);
      }
      final equals = text.indexOf('=', at);
      if (equals < 0) fail('an attribute without a value');
      final key = text.substring(at, equals).trim();
      at = equals + 1;
      space();
      final quote = text[at];
      if (quote != '"' && quote != "'") fail('an unquoted attribute');
      final close = text.indexOf(quote, at + 1);
      if (close < 0) fail('an unterminated attribute');
      attributes[key] = lvXmlUnescape(text.substring(at + 1, close));
      at = close + 1;
    }
  }

  String attribute(Map<String, String> attributes, String name) =>
      attributes.remove(name) ?? fail('a tag without its $name attribute');
  void noMore(Map<String, String> attributes) {
    if (attributes.isNotEmpty) fail('unexpected attributes ${attributes.keys.join(', ')}');
  }

  LvLibraryFile file() {
    if (text.startsWith('<?xml')) {
      final end = text.indexOf('?>');
      if (end < 0) fail('an unterminated declaration');
      at = end + 2;
    }
    final lineBreak = text.indexOf('\n', at);
    final lineEnding = lineBreak > 0 && text.codeUnitAt(lineBreak - 1) == 0x0d ? LvLineEnding.crlf : LvLineEnding.lf;
    space();
    final root = tag();
    final kind = LvLibraryKind.values.where((k) => k.rootElement == root.name).firstOrNull;
    if (kind == null) fail('not a LabVIEW library root: <${root.name}>');
    final version = LvVersion.parse(attribute(root.attributes, 'LVVersion'));
    if (kind == LvLibraryKind.project && attribute(root.attributes, 'Type') != 'Project') {
      fail('a project of another type');
    }
    noMore(root.attributes);
    final (properties, items) = root.empty ? (const <LvProperty>[], const <LvItem>[]) : children(root.name);
    space();
    if (at != text.length) fail('content after the root');
    return LvLibraryFile(kind: kind, version: version, lineEnding: lineEnding, properties: properties, items: items);
  }

  (List<LvProperty>, List<LvItem>) children(String parent) {
    final properties = <LvProperty>[];
    final items = <LvItem>[];
    while (true) {
      space();
      if (text.startsWith('</', at)) {
        expect('</$parent');
        space();
        expect('>');
        return (properties.isEmpty ? const [] : properties, items.isEmpty ? const [] : items);
      }
      final child = tag();
      final attributes = child.attributes;
      if (child.name == 'Property') {
        final name = attribute(attributes, 'Name');
        final typeName = attribute(attributes, 'Type');
        noMore(attributes);
        var raw = '';
        if (!child.empty) {
          final end = text.indexOf('</Property>', at);
          if (end < 0) fail('an unterminated property');
          raw = text.substring(at, end);
          at = end + '</Property>'.length;
        }
        final xml = typeName == LvPropertyType.xml.text;
        if (!xml && raw.contains('<')) fail('markup in a $typeName property');
        properties.add(LvProperty(name, typeName, xml ? raw : lvXmlUnescape(raw)));
      } else if (child.name == 'Item') {
        final typeName = attribute(attributes, 'Type');
        final name = attribute(attributes, 'Name');
        final url = attributes.remove('URL');
        noMore(attributes);
        final (ownProperties, ownItems) = child.empty ? (const <LvProperty>[], const <LvItem>[]) : children('Item');
        items.add(
          LvItem(
            name: name,
            type: LvItemType.of(typeName),
            typeName: typeName,
            url: url,
            properties: ownProperties,
            items: ownItems,
          ),
        );
      } else {
        fail('an unexpected <${child.name}>');
      }
    }
  }
}
