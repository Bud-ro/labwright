import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'lv_known_property.dart';
import 'lv_values.dart';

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

  /// Markup, its whitespace-only text dropped.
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

/// One `Property`: its [name], its `Type` attribute as written, and its text; for an
/// [LvPropertyType.xml] property, its markup.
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
  const LvLibraryFile({required this.kind, required this.version, this.properties = const [], this.items = const []});

  /// Parses a file's bytes, UTF-8 with or without a byte order mark; an element or attribute the
  /// format does not have is refused.
  factory LvLibraryFile.parse(Uint8List bytes) {
    final root = XmlDocument.parse(utf8.decode(bytes)).rootElement;
    final kind =
        LvLibraryKind.values.where((k) => k.rootElement == root.name.local).firstOrNull ??
        (throw FormatException('not a LabVIEW library root: <${root.name.local}>'));
    final project = kind == LvLibraryKind.project;
    final attributes = _attributes(root, [if (project) 'Type', 'LVVersion']);
    if (project && attributes['Type'] != 'Project') throw const FormatException('a project of another type');
    final (properties, items) = _children(root);
    return LvLibraryFile(
      kind: kind,
      version: LvVersion.parse(attributes['LVVersion']!),
      properties: properties,
      items: items,
    );
  }
  final LvLibraryKind kind;

  /// The root's `LVVersion`.
  final LvVersion version;
  final List<LvProperty> properties;
  final List<LvItem> items;

  /// The file in one canonical form: a byte order mark, the XML declaration, one element per line
  /// indented by a tab per level, line feeds, and a property's text as it is.
  Uint8List toBytes() {
    XmlElement node(String name, Map<String, String?> attributes, List<LvProperty> properties, List<LvItem> items) =>
        XmlElement(
          XmlName(name),
          [
            for (final MapEntry(:key, :value) in attributes.entries)
              if (value != null) XmlAttribute(XmlName(key), value),
          ],
          [
            for (final p in properties)
              XmlElement(
                XmlName('Property'),
                [XmlAttribute(XmlName('Name'), p.name), XmlAttribute(XmlName('Type'), p.typeName)],
                p.typeName == LvPropertyType.xml.text
                    ? [for (final child in XmlDocumentFragment.parse(p.text).children) child.copy()]
                    : [if (p.text.isNotEmpty) XmlText(p.text)],
                false,
              ),
            for (final item in items)
              node('Item', {'Name': item.name, 'Type': item.typeName, 'URL': item.url}, item.properties, item.items),
          ],
        );
    final root = node(
      kind.rootElement,
      {
        if (kind == LvLibraryKind.project) 'Type': 'Project',
        'LVVersion': version.text,
      },
      properties,
      items,
    );
    final text = root.toXmlString(
      pretty: true,
      indent: '\t',
      entityMapping: const _Entities(),
      preserveWhitespace: (node) => node is XmlElement && node.name.local == 'Property',
    );
    return utf8.encode("\uFEFF<?xml version='1.0' encoding='UTF-8'?>\n$text\n");
  }

  LvLibraryFile copyWith({
    LvLibraryKind? kind,
    LvVersion? version,
    List<LvProperty>? properties,
    List<LvItem>? items,
  }) => LvLibraryFile(
    kind: kind ?? this.kind,
    version: version ?? this.version,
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

final class _Entities extends XmlDefaultEntityMapping {
  const _Entities() : super.xml();
  @override
  String encodeText(String input) => super.encodeText(input).replaceAll('>', '&gt;');
  @override
  String encodeAttributeValue(String input, XmlAttributeType type) =>
      super.encodeAttributeValue(input, type).replaceAll('>', '&gt;');
}

Map<String, String> _attributes(XmlElement element, List<String> required, [List<String> optional = const []]) {
  final values = {for (final a in element.attributes) a.name.local: a.value};
  for (final name in values.keys) {
    if (!required.contains(name) && !optional.contains(name)) {
      throw FormatException('a <${element.name.local}> with an unexpected $name attribute');
    }
  }
  for (final name in required) {
    if (!values.containsKey(name)) throw FormatException('a <${element.name.local}> without its $name attribute');
  }
  return values;
}

(List<LvProperty>, List<LvItem>) _children(XmlElement element) {
  final properties = <LvProperty>[];
  final items = <LvItem>[];
  for (final node in element.children) {
    if (node is XmlText && node.value.trim().isEmpty) continue;
    if (node is! XmlElement) throw FormatException('unexpected content in a <${element.name.local}>: $node');
    if (node.name.local == 'Property') {
      final a = _attributes(node, const ['Name', 'Type']);
      final typeName = a['Type']!;
      if (typeName == LvPropertyType.xml.text) {
        final markup = node.copy();
        for (final blank in markup.descendants.whereType<XmlText>().where((t) => t.value.trim().isEmpty).toList()) {
          blank.parent!.children.remove(blank);
        }
        properties.add(LvProperty(a['Name']!, typeName, markup.children.map((c) => c.toXmlString()).join()));
      } else {
        if (node.childElements.isNotEmpty) throw FormatException('markup in a $typeName property');
        properties.add(LvProperty(a['Name']!, typeName, node.innerText));
      }
    } else if (node.name.local == 'Item') {
      final a = _attributes(node, const ['Name', 'Type'], const ['URL']);
      final (ownProperties, ownItems) = _children(node);
      items.add(
        LvItem(
          name: a['Name']!,
          type: LvItemType.of(a['Type']!),
          typeName: a['Type'],
          url: a['URL'],
          properties: ownProperties,
          items: ownItems,
        ),
      );
    } else {
      throw FormatException('an unexpected <${node.name.local}>');
    }
  }
  return (properties.isEmpty ? const [] : properties, items.isEmpty ? const [] : items);
}
